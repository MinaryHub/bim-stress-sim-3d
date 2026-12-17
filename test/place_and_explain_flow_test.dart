import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/engine/app_l10n.dart';
import 'package:bim_stress_sim/engine/dxf_importer.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/ifc_importer.dart';
import 'package:bim_stress_sim/engine/object_placement_analyzer.dart';
import 'package:bim_stress_sim/engine/smart_input_autofill.dart';
import 'package:bim_stress_sim/main.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  setUp(() => AppL10n.setLang(AppLang.en));
  tearDown(() => AppL10n.setLang(AppLang.en));

  group('Unit: Building & Equipment Drawing Auto-Fill + Easy Load Explainer', () {
    test('BuildingDrawingAutoFill extracts general notes, DXF, IFC & embedded equipment schedule', () {
      final base = BuildingPresets.rcOffice5F;

      final notesRes = BuildingDrawingAutoFill.fromText(
        BuildingDrawingAutoFill.sampleGeneralNotes,
        base: base,
        sourceName: 'S-001.txt',
      );
      expect(notesRes.hasAny, isTrue);
      expect(notesRes.config.stories, equals(6));
      expect(notesRes.config.storyHeightM, closeTo(3.9, 1e-6));
      expect(notesRes.config.baysX, equals(4));
      expect(notesRes.config.spanXM, closeTo(7.2, 1e-6));
      expect(notesRes.config.baysY, equals(3));
      expect(notesRes.config.spanYM, closeTo(6.6, 1e-6));
      expect(notesRes.config.material.code, equals('CONC-C27'));
      expect(notesRes.config.slabThicknessMm, closeTo(200, 1e-6));
      expect(notesRes.config.columnSection.code, equals('C-600x600'));
      expect((notesRes.config.beamXSection.heightMm - 700).abs(), lessThanOrEqualTo(50));
      expect(notesRes.config.occupancy, equals(OccupancyType.office));
      expect(notesRes.config.liveLoadKNm2, closeTo(3.0, 1e-6));
      expect(notesRes.embeddedEquipment, isEmpty);

      // DXF import
      final dxfRes = BuildingDrawingAutoFill.fromText(
        DxfPlanImporter.sampleKoreanBlueprintDxf,
        base: base,
        sourceName: 'plan.dxf',
        extension: 'dxf',
      );
      expect(dxfRes.hasAny, isTrue);
      expect(dxfRes.formatLabel, equals('DXF'));
      expect(dxfRes.config.baysX, greaterThanOrEqualTo(2));

      // IFC 4.3 import
      final ifcRes = BuildingDrawingAutoFill.fromText(
        Ifc43Importer.sampleKoreanIfc43,
        base: base,
        sourceName: 'model.ifc',
        extension: 'ifc',
      );
      expect(ifcRes.hasAny, isTrue);
      expect(ifcRes.formatLabel, contains('IFC'));

      // Combined notes + equipment schedule from raw PDF-like bytes:
      // Ensure LL = 3.0 kN/m2 is NOT misparsed as discrete object weight!
      final combinedBytes = Uint8List.fromList(
        utf8.encode(
          '${BuildingDrawingAutoFill.sampleGeneralNotes}\n${EquipmentSpecAutoFill.sampleSchedule}',
        ),
      );
      final pdfRes = BuildingDrawingAutoFill.fromBytesOrText(
        bytes: combinedBytes,
        base: base,
        sourceName: 'plan_and_equip.pdf',
        extension: 'pdf',
      );
      expect(pdfRes.formatLabel, equals('PDF'));
      expect(pdfRes.config.stories, equals(6));
      expect(pdfRes.embeddedEquipment.length, equals(3));
      expect(
        pdfRes.embeddedEquipment.map((e) => e.weightKg).toList(),
        equals([6500.0, 850.0, 3800.0]),
      );
    });

    test('EquipmentSpecAutoFill parses single specs, Korean units, impact factors & multi-line schedules', () {
      // Single English spec sheet
      final ahu = EquipmentSpecAutoFill.parse(
        EquipmentSpecAutoFill.sampleSpecSheet,
        maxFloor: 6,
      );
      expect(ahu.hasAny, isTrue);
      expect(ahu.weightKg, closeTo(3850, 1e-6));
      expect(ahu.widthM, closeTo(2.8, 1e-6));
      expect(ahu.depthM, closeTo(1.6, 1e-6));
      expect(ahu.heightM, closeTo(2.1, 1e-6));
      expect(ahu.floor, equals(5));
      expect(ahu.impactFactor, closeTo(1.25, 1e-6));

      // Korean spec text with tons & rotating / moving impact
      final cnc = EquipmentSpecAutoFill.parse(
        '장비명: 고속 CNC 프레스\n무게 4.2톤, 크기 2400 x 1600 x 1900 mm, 설치층 2층',
        maxFloor: 5,
      );
      expect(cnc.name, contains('CNC'));
      expect(cnc.weightKg, closeTo(4200, 1e-6));
      expect(cnc.widthM, closeTo(2.4, 1e-6));
      expect(cnc.depthM, closeTo(1.6, 1e-6));
      expect(cnc.heightM, closeTo(1.9, 1e-6));
      expect(cnc.floor, equals(2));
      expect(cnc.impactFactor, closeTo(1.25, 1e-6));

      final forklift = EquipmentSpecAutoFill.parse(
        '2.5t 전동 지게차 1200x2400x2100mm 2F 4,200 kg',
        maxFloor: 5,
      );
      expect(forklift.impactFactor, closeTo(1.35, 1e-6));

      // Ensure distributed floor load (kg/m² / kN/m²) is NOT misread as object weight
      final distOnly = EquipmentSpecAutoFill.parse('Floor Load LL = 3.0 kN/m2, 250 kg/m²');
      expect(distOnly.weightKg, isNull);

      // Multi-line schedule spread cleanly
      final cfg = BuildingPresets.rcOffice5F;
      final sched = EquipmentSpecAutoFill.parseSchedule(
        EquipmentSpecAutoFill.sampleSchedule,
        config: cfg,
      );
      expect(sched.length, equals(3));
      final coords = sched.map((e) => '${e.xM},${e.yM}').toSet();
      expect(coords.length, equals(3));
      for (final item in sched) {
        expect(item.xM, inInclusiveRange(0.0, cfg.totalWidthX));
        expect(item.yM, inInclusiveRange(0.0, cfg.totalDepthY));
      }
    });

    test('EasyLoadExplainer produces 6 clear plain-language steps in both EN and KO', () {
      const mri = PlacedObjectSpec(
        id: 'EX-MRI',
        name: 'MRI Scanner',
        floor: 3,
        xM: 10.8,
        yM: 7.2,
        widthM: 2.2,
        depthM: 1.8,
        heightM: 2.1,
        weightKg: 4500,
      );
      final cfg = BuildingPresets.rcOffice5F.copyWith(placedObjects: [mri]);
      final res = StructuralFemSolver.solve(cfg);
      final assess = ObjectPlacementAnalyzer.assess(
        config: cfg,
        currentResult: res,
        target: mri,
      );

      AppL10n.setLang(AppLang.en);
      final enExp = EasyLoadExplainer.explain(assessment: assess, config: cfg);
      expect(enExp.steps.length, equals(6));
      expect(enExp.steps[0].body, contains('cars'));
      expect(enExp.steps[1].body, contains('kg per m²'));
      expect(enExp.steps[2].body, contains('%'));
      expect(enExp.steps[3].body, contains('cup'));
      expect(enExp.steps[5].body, contains('kg'));
      expect(enExp.nearestColumnSharePercent, inInclusiveRange(1, 100));
      expect(enExp.toPlainText(), contains('Bottom line'));

      AppL10n.setLang(AppLang.ko);
      final koExp = EasyLoadExplainer.explain(assessment: assess, config: cfg);
      expect(koExp.steps.length, equals(6));
      expect(koExp.steps[0].title, equals('얼마나 무거운가요?'));
      expect(koExp.steps[0].body, contains('승용차'));
      expect(koExp.steps[1].body, contains('1m²당'));
      expect(koExp.steps[2].title, equals('무게는 어디로 전달되나요?'));
      expect(koExp.steps[2].body, contains('%'));
      expect(koExp.steps[3].body, contains('물컵'));
    });
  });

  group('Widget: Guided Building/Equipment Input & Plain-Language Flow', () {
    testWidgets(
        'Desktop (1440x900) Easy Mode supports drawing auto-fill, manual building/equipment edit, heatmap tap & EN/KO explanation',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const BimStressSimApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Switch to Easy Mode
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      // 1. Open Drawing Auto-Fill dialog and apply sampleGeneralNotes (6F)
      await tester.ensureVisible(
        find.byKey(const Key('easyUploadBuildingDrawingButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('easyUploadBuildingDrawingButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('drawingAutoFillTextField')), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirmDrawingAutoFillButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('buildingAutoFillBadges')), findsOneWidget);
      expect(find.textContaining('6F •'), findsWidgets);

      // Edit building slab thickness manually to 240mm
      await tester.ensureVisible(find.byKey(const Key('buildingSlabMmField')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('buildingSlabMmField')),
        '240',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('applyManualBuildingButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('applyManualBuildingButton')));
      await tester.pumpAndSettle();
      expect(find.textContaining('240mm'), findsWidgets);

      // 2. Open Equipment Spec Auto-Fill dialog and apply sample spec sheet
      await tester.ensureVisible(
        find.byKey(const Key('autoFillEquipmentSpecButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('autoFillEquipmentSpecButton')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('equipmentAutoFillTextField')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('confirmEquipmentAutoFillButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('equipmentAutoFillBadges')), findsOneWidget);
      expect(find.byKey(const Key('easyLoadExplanationCard')), findsOneWidget);
      expect(find.textContaining('AHU-200 Air Handling Unit'), findsWidgets);

      // 3. Add a custom item and enter custom weight & name manually
      await tester.ensureVisible(find.byKey(const Key('addCustomObjectButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('addCustomObjectButton')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('equipNameField')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('equipNameField')),
        'My Heavy Rack',
      );
      await tester.enterText(
        find.byKey(const Key('equipWeightKgField')),
        '3200',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('applyManualEquipmentButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('applyManualEquipmentButton')));
      await tester.pumpAndSettle();

      expect(find.textContaining('My Heavy Rack'), findsWidgets);

      // 4. Tap floorSafeZoneHeatmap to relocate cleanly & verify live readout
      await tester.tap(find.byKey(const Key('floorSafeZoneHeatmap')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('safeMapLiveReadoutStrip')), findsOneWidget);

      // 5. Switch language to Korean & verify Korean plain-language explanation card
      await tester.tap(find.byKey(const Key('languageToggleButton')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('easyLoadExplanationCard')),
      );
      await tester.pumpAndSettle();
      expect(find.text('쉬운 하중 계산 설명서'), findsOneWidget);
      expect(find.textContaining('얼마나 무거운가요?'), findsOneWidget);
      expect(find.textContaining('무게는 어디로 전달되나요?'), findsOneWidget);
    });

    testWidgets(
        'Mobile (412x915) renders Easy Mode & Pro Objects manual editors + Easy Explanation with zero overflow',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const BimStressSimApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Open Easy Mode on mobile
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('easyManualBuildingToggleButton')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('easyManualBuildingToggleButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualBuildingConditionsCard')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('manualEquipmentEditorToggle')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('manualEquipmentEditorToggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualEquipmentConditionsCard')), findsOneWidget);
      expect(find.byKey(const Key('easyLoadExplanationCard')), findsOneWidget);

      // Switch back to Pro mode & inspect Mobile 'Objects' tab manual editors
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Objects'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('proManualBuildingToggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proManualBuildingToggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualBuildingConditionsCard')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('proAddCustomObjectButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proAddCustomObjectButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualEquipmentConditionsCard')), findsOneWidget);
      expect(find.byKey(const Key('easyLoadExplanationCard')), findsOneWidget);
    });
  });
}
