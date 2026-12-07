import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';

import 'package:bim_stress_sim/engine/app_l10n.dart';
import 'package:bim_stress_sim/engine/envelope_and_path_analyzer.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/modal_vibration_analyzer.dart';
import 'package:bim_stress_sim/engine/object_placement_analyzer.dart';
import 'package:bim_stress_sim/engine/pdf_blueprint_parser.dart';
import 'package:bim_stress_sim/engine/pdf_report_generator.dart';
import 'package:bim_stress_sim/engine/plain_language_explainer.dart';
import 'package:bim_stress_sim/engine/plate_slab_fem.dart';
import 'package:bim_stress_sim/engine/project_store.dart';
import 'package:bim_stress_sim/engine/rust_ffi_solver.dart';
import 'package:bim_stress_sim/engine/unit_converter.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  setUp(() => AppL10n.setLang(AppLang.en));
  tearDown(() => AppL10n.setLang(AppLang.en));

  group('v4.0 Commercial Edition Verification (Plate FEM, Modal, Envelope, Moving Path, PDF, Easy Guide)', () {
    test('Mindlin-Reissner Q4 Plate Shell FEM solves floor deflection & models slab openings', () {
      final cfg = BuildingPresets.rcOffice5F;
      final solidPlate = PlateSlabFemSolver.solveFloorSlab(
        config: cfg,
        targetFloor: 3,
        nx: 10,
        ny: 8,
      );
      expect(solidPlate.maxDeflectionMm, greaterThan(0.1));
      expect(solidPlate.maxPlateStressMpa, greaterThan(0.1));
      expect(solidPlate.openingCount, equals(0));

      final withOpening = PlateSlabFemSolver.solveFloorSlab(
        config: cfg,
        targetFloor: 3,
        openings: const [
          SlabOpening(
            id: 'OPN-1',
            label: '계단실',
            floor: 0,
            xM: 7.2,
            yM: 3.6,
            widthM: 3.0,
            depthM: 2.6,
          ),
        ],
        nx: 10,
        ny: 8,
      );
      expect(withOpening.openingCount, equals(1));
      // Opening removes active elements
      final inactiveCount = withOpening.activeCellMask
          .expand((r) => r)
          .where((a) => !a)
          .length;
      expect(inactiveCount, greaterThan(0));
    });

    test('Modal Eigenvalue (Rust FFI v4.0) & AISC DG11 Floor Vibration detects RPM resonance', () {
      expect(RustFfiSolver.abiVersion, greaterThanOrEqualTo(400));
      final cfg = BuildingPresets.rcOffice5F;
      final plate = PlateSlabFemSolver.solveFloorSlab(
        config: cfg,
        targetFloor: 3,
        nx: 8,
        ny: 6,
      );

      final calm = ModalVibrationAnalyzer.analyze(
        config: cfg,
        plateResult: plate,
        equipmentOperatingRpm: 0,
      );
      expect(calm.buildingModes.length, equals(3));
      expect(
        calm.buildingModes[0].frequencyHz,
        lessThan(calm.buildingModes[1].frequencyHz),
      );
      expect(calm.isResonanceRisk, isFalse);
      expect(calm.floorNaturalFreqHz, greaterThan(2.0));

      // Tune RPM directly to floor natural frequency -> must trigger resonance risk
      final resonantRpm = calm.floorNaturalFreqHz * 60.0;
      final resonantEn = ModalVibrationAnalyzer.analyze(
        config: cfg,
        plateResult: plate,
        equipmentOperatingRpm: resonantRpm,
      );
      expect(resonantEn.isResonanceRisk, isTrue);
      expect(resonantEn.plainLanguageSummary.toLowerCase(), contains('resonance'));

      // Verify Korean output when language is switched to KO
      AppL10n.setLang(AppLang.ko);
      final resonantKo = ModalVibrationAnalyzer.analyze(
        config: cfg,
        plateResult: plate,
        equipmentOperatingRpm: resonantRpm,
      );
      expect(resonantKo.plainLanguageSummary, contains('공진'));
    });

    test('All-Combo Envelope (LC1..LC7), Moving Load Path & Object Clearance checks work accurately', () {
      final mri = PlacedObjectPresets.catalog.first;
      final overlappingObj = mri.copyWith(
        id: 'OBJ-2',
        name: '인접 UPS',
        xM: mri.xM + 0.5,
      );
      final cfg = BuildingPresets.rcOffice5F.copyWith(
        placedObjects: [mri, overlappingObj],
      );

      final env = EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(cfg);
      expect(env.entries.length, equals(LoadCombinationType.values.length));
      expect(env.worstCodeRatio, greaterThan(0.0));
      expect(env.memberMaxRatio.isNotEmpty, isTrue);

      final warnings =
          EnvelopeAndPathAnalyzer.checkObjectClearances(cfg.placedObjects);
      expect(warnings.isNotEmpty, isTrue);
      expect(warnings.first.isOverlapping, isTrue);

      final pathRes = EnvelopeAndPathAnalyzer.analyzeMovingPath(
        config: cfg,
        object: mri,
        waypoints: [
          const PathWaypoint(xM: 1.0, yM: 1.0, label: '반입구'),
          PathWaypoint(xM: mri.xM, yM: mri.yM, label: '설치위치'),
        ],
        sampleSteps: 6,
      );
      expect(pathRes.steps.length, equals(7));
      expect(pathRes.totalPathLengthM, greaterThan(5.0));
      expect(pathRes.plainLanguageVerdict.isNotEmpty, isTrue);
    });

    test('Plain-Language Explainer & Commercial A4 PDF Generator produce valid outputs', () {
      final mri = PlacedObjectPresets.catalog.first;
      final cfg = BuildingPresets.rcOffice5F.copyWith(placedObjects: [mri]);
      final res = StructuralFemSolver.solve(cfg);
      final assessments = ObjectPlacementAnalyzer.evaluateAll(
        config: cfg,
        currentResult: res,
      );
      final plate = PlateSlabFemSolver.solveFloorSlab(
        config: cfg,
        targetFloor: mri.floor,
        nx: 8,
        ny: 6,
      );
      final modal = ModalVibrationAnalyzer.analyze(
        config: cfg,
        plateResult: plate,
      );

      final plain = PlainLanguageExplainer.explain(
        result: res,
        objectAssessments: assessments,
        plateResult: plate,
        modalResult: modal,
      );
      expect(plain.safetyScore, inInclusiveRange(5, 99));
      expect(plain.metricCards.length, greaterThanOrEqualTo(4));
      expect(plain.glossary.length, greaterThanOrEqualTo(5));
      expect(plain.easyActionSteps.isNotEmpty, isTrue);

      final env = EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(cfg);
      final pdfBytes = CommercialPdfReportGenerator.generateReportBytes(
        result: res,
        objectAssessments: assessments,
        plainReport: plain,
        plateResult: plate,
        modalResult: modal,
        envelopeResult: env,
      );
      final header = latin1.decode(pdfBytes.sublist(0, 8));
      final tail = latin1.decode(pdfBytes.sublist(pdfBytes.length - 10));
      expect(header, startsWith('%PDF-1.4'));
      expect(tail, contains('%%EOF'));
      expect(pdfBytes.length, greaterThan(3500));
    });

    test('Blueprint Schedule Parser, UnitConverter & UndoRedoStack work cleanly', () {
      const sampleNotes =
          'GENERAL NOTES: CONC fck=30 MPa, SLAB THK 250, C1 700x700, G1 400x700, LIVE LOAD 5.0 kN/m2';
      final specs = BlueprintScheduleParser.extractSpecsFromBytesOrText(
        text: sampleNotes,
        sourceFileName: 'S-101.pdf',
      );
      expect(specs.length, equals(5));
      var cfg = BuildingPresets.rcOffice5F;
      for (final s in specs) {
        cfg = s.applyTo(cfg);
      }
      expect(cfg.slabThicknessMm, equals(250.0));
      expect(cfg.liveLoadKNm2, equals(5.0));

      expect(UnitConverter.formatForce(9.80665, UnitSystem.metricTonf), contains('1.0 tonf'));
      expect(UnitConverter.formatDisplacement(25.4, UnitSystem.usImperial), contains('1.00 in'));

      final stack = UndoRedoStack<int>();
      stack.record(1);
      stack.record(2);
      expect(stack.undo(3), equals(2));
      expect(stack.redo(2), equals(3));
    });
  });
}
