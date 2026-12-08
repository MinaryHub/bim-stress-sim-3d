import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/engine/app_l10n.dart';
import 'package:bim_stress_sim/engine/async_solver_pipeline.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/modal_vibration_analyzer.dart';
import 'package:bim_stress_sim/engine/object_placement_analyzer.dart';
import 'package:bim_stress_sim/engine/plain_language_explainer.dart';
import 'package:bim_stress_sim/engine/plate_slab_fem.dart';
import 'package:bim_stress_sim/engine/rsa_and_vv_engine.dart';
import 'package:bim_stress_sim/engine/smart_auto_fixer.dart';
import 'package:bim_stress_sim/main.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  setUp(() => AppL10n.setLang(AppLang.en));
  tearDown(() => AppL10n.setLang(AppLang.en));

  group('Phase 1: Easy Mode Safe-Zone Heatmap & 1-Click Auto-Fixer', () {
    test('FloorSafeZoneMap identifies column-adjacent Green Zone with lower ratio than mid-bay', () {
      final base = BuildingPresets.rcOffice5F;
      final res = StructuralFemSolver.solve(base);

      final map = SmartAutoFixer.computeFloorSafeZoneMap(
        config: base,
        baseResult: res,
        floor: 3,
        weightKg: 6500,
        widthM: 2.0,
        depthM: 2.0,
        nx: 12,
        ny: 10,
      );

      expect(map.ratioGrid.length, equals(10));
      expect(map.ratioGrid.first.length, equals(12));
      expect(map.allowableKgGrid.length, equals(10));
      expect(map.bestSafeX, inInclusiveRange(0.0, base.totalWidthX));
      expect(map.bestSafeY, inInclusiveRange(0.0, base.totalDepthY));
      expect(map.safeAreaPercent, inInclusiveRange(0.0, 100.0));

      // Best safe spot near a column should have strictly lower governing ratio than worst mid-bay cell
      double worstCellRatio = 0.0;
      for (final row in map.ratioGrid) {
        for (final r in row) {
          if (r > worstCellRatio) worstCellRatio = r;
        }
      }
      expect(map.bestSafeRatio, lessThan(worstCellRatio));
    });

    test('SmartAutoFixer.generateEasyFixes produces verified fixes that reduce governing ratio', () {
      final heavyMidBay = PlacedObjectPresets.catalog.first.copyWith(
        id: 'TEST-HEAVY',
        name: 'Heavy Press',
        weightKg: 9500,
        widthM: 1.5,
        depthM: 1.5,
        floor: 3,
        xM: 4.0, // Mid-bay
        yM: 3.5,
      );
      final cfg = BuildingPresets.rcOffice5F.copyWith(
        slabThicknessMm: 160,
        placedObjects: [heavyMidBay],
      );
      final res = StructuralFemSolver.solve(cfg);
      final assessments = ObjectPlacementAnalyzer.evaluateAll(
        config: cfg,
        currentResult: res,
      );
      final plain = PlainLanguageExplainer.explain(
        result: res,
        objectAssessments: assessments,
      );

      final fixes = SmartAutoFixer.generateEasyFixes(
        config: cfg,
        currentResult: res,
        assessments: assessments,
        currentPlainReport: plain,
      );

      expect(fixes, isNotEmpty);
      expect(
        fixes.any((f) => f.kind == AutoFixKind.moveToSafeSpot),
        isTrue,
      );
      expect(
        fixes.any((f) => f.kind == AutoFixKind.spreaderPlate),
        isTrue,
      );
      expect(
        fixes.any((f) => f.kind == AutoFixKind.upgradeStructure),
        isTrue,
      );

      // At least one fix must strictly reduce the ratio / improve safety
      expect(fixes.any((f) => f.improvesSafety), isTrue);

      // Verify spreader plate fix actually widens the object footprint
      final spreader = fixes.firstWhere((f) => f.kind == AutoFixKind.spreaderPlate);
      final patchedObj = spreader.patchedConfig.placedObjects.last;
      expect(patchedObj.widthM, greaterThan(heavyMidBay.widthM));
      expect(patchedObj.depthM, greaterThan(heavyMidBay.depthM));
    });
  });

  group('Phase 2: Non-Blocking Background Isolate Pipeline', () {
    test('AsyncSolverPipeline executes Envelope, Plate FEM, Safe-Zone Map, VE & V&V in Isolates', () async {
      final cfg = BuildingPresets.rcOffice5F;
      final baseRes = StructuralFemSolver.solve(cfg);

      final env = await AsyncSolverPipeline.solveAllCombosEnvelopeAsync(cfg);
      expect(env, isNotNull);
      expect(env!.entries.length, equals(LoadCombinationType.values.length));

      final plate = await AsyncSolverPipeline.solveFloorSlabAsync(
        config: cfg,
        targetFloor: 3,
        nx: 10,
        ny: 8,
      );
      expect(plate.maxDeflectionMm, greaterThan(0.0));

      final safeMap = await AsyncSolverPipeline.computeFloorSafeZoneMapAsync(
        config: cfg,
        baseResult: baseRes,
        floor: 3,
        weightKg: 4500,
        widthM: 2.2,
        depthM: 2.2,
      );
      expect(safeMap, isNotNull);
      expect(safeMap!.ratioGrid.length, equals(10));

      final ve = await AsyncSolverPipeline.optimizeSectionsVeAsync(
        config: cfg,
        currentResult: baseRes,
        targetMaxRatio: 0.85,
      );
      expect(ve.iterationsEvaluated, greaterThan(0));
      expect(ve.afterMaxRatio, lessThanOrEqualTo(0.85 + 1e-6));

      final vv = await AsyncSolverPipeline.runVvBenchmarksAsync();
      expect(vv.cases.length, equals(5));
      expect(vv.allPassed, isTrue);
    });
  });

  group('Phase 3: Pro-Grade Fidelity (Cracked RC, Winkler Soil, RSA, VE & V&V)', () {
    test('KDS 41 17 00 Cracked RC stiffness (0.35Ig/0.70Ig) amplifies seismic drift while preserving equilibrium', () {
      final grossCfg = BuildingPresets.rcOffice5F.copyWith(
        loadCombination: LoadCombinationType.ulsSeismicX,
        shearWalls: const [],
        lateralConfig: const LateralLoadConfig(useCrackedRcStiffness: false),
      );
      final crackedCfg = grossCfg.copyWith(
        lateralConfig: const LateralLoadConfig(useCrackedRcStiffness: true),
      );

      final rGross = StructuralFemSolver.solve(grossCfg);
      final rCracked = StructuralFemSolver.solve(crackedCfg);

      expect(rCracked.maxDeflectionMm, greaterThan(rGross.maxDeflectionMm * 1.30));
      expect(rCracked.qaQc.equilibriumErrorPercent, lessThan(0.01));
      expect(rCracked.qaQc.lateralEquilibriumErrorPercent, lessThan(0.01));

      // Verify JSON serialization round-trip of new LateralLoadConfig fields
      final json = crackedCfg.lateralConfig.toJson();
      final decoded = LateralLoadConfig.fromJson(json);
      expect(decoded.useCrackedRcStiffness, isTrue);
      expect(decoded.soilSpringKsMNm3, equals(0.0));
      expect(decoded.footingPadAreaM2, closeTo(4.84, 1e-6));
    });

    test('Winkler Elastic Soil Spring computes exact foundation settlement uz = -Rz/(ks*Af) with 0.00% equilibrium error', () {
      const ksMNm3 = 25.0;
      const afM2 = 4.84;
      final cfg = BuildingPresets.rcOffice5F.copyWith(
        lateralConfig: const LateralLoadConfig(
          soilSpringKsMNm3: ksMNm3,
          footingPadAreaM2: afM2,
        ),
      );
      expect(cfg.lateralConfig.hasWinklerSoilSpring, isTrue);

      final res = StructuralFemSolver.solve(cfg);
      expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));

      final supports = res.nodes.where((n) => n.isSupport).toList();
      expect(supports, isNotEmpty);

      final kzKNPerM = ksMNm3 * 1000.0 * afM2;
      double maxSettlementMm = 0.0;
      for (final s in supports) {
        final expectedUzM = -s.reactionZ / kzKNPerM;
        final actualUzM = s.uz;
        final errPct =
            ((actualUzM - expectedUzM).abs() / expectedUzM.abs().clamp(1e-9, 1e9)) *
                100.0;
        expect(errPct, lessThan(0.1));
        if ((-actualUzM * 1000.0) > maxSettlementMm) {
          maxSettlementMm = -actualUzM * 1000.0;
        }
      }
      expect(maxSettlementMm, greaterThan(0.1));

      // Round-trip check
      final rt = LateralLoadConfig.fromJson(cfg.lateralConfig.toJson());
      expect(rt.soilSpringKsMNm3, closeTo(ksMNm3, 1e-6));
      expect(rt.footingPadAreaM2, closeTo(afM2, 1e-6));
    });

    test('KDS 41 17 00 RSA (CQC & SRSS) satisfies 90% modal mass participation & 0.85 V_ELF lower bound', () {
      final cfg = BuildingPresets.rcOffice5F.copyWith(
        loadCombination: LoadCombinationType.ulsSeismicX,
      );
      final res = StructuralFemSolver.solve(cfg);
      final plate = PlateSlabFemSolver.solveFloorSlab(
        config: cfg,
        targetFloor: 3,
        nx: 8,
        ny: 6,
      );
      final modal = ModalVibrationAnalyzer.analyze(
        config: cfg,
        plateResult: plate,
      );

      final rsa = RsaSeismicAnalyzer.analyze(
        config: cfg,
        result: res,
        modalResult: modal,
      );

      expect(rsa.sdsG, greaterThan(0.1));
      expect(rsa.sd1G, greaterThan(0.05));
      expect(rsa.totalMassParticipationPercent, greaterThanOrEqualTo(90.0));
      expect(rsa.satisfies90PercentMass, isTrue);
      expect(rsa.cqcBaseShearKN, greaterThan(0.0));
      expect(rsa.srssBaseShearKN, greaterThan(0.0));
      expect(rsa.kdsScaleFactor, greaterThanOrEqualTo(1.0));
      expect(
        rsa.designBaseShearKN,
        greaterThanOrEqualTo(0.85 * rsa.elfStaticBaseShearKN - 1e-2),
      );
      expect(rsa.modes, isNotEmpty);
    });

    test('KDS 41 VE Section Optimizer retrofits overstressed structures to <= 85% code ratio', () {
      final undersized = BuildingPresets.rcOffice5F.copyWith(
        columnSection: SectionSpec.columnByCode('C-450x450'),
        beamXSection: SectionSpec.beamByCode('G-350x550'),
        beamYSection: SectionSpec.beamByCode('G-350x550'),
        liveLoadKNm2: 6.5,
      );
      final beforeRes = StructuralFemSolver.solve(undersized);
      final ve = SmartAutoFixer.optimizeSectionsVE(
        config: undersized,
        currentResult: beforeRes,
        targetMaxRatio: 0.85,
      );

      expect(ve.targetSatisfied, isTrue);
      expect(ve.afterMaxRatio, lessThanOrEqualTo(0.85));
      expect(ve.iterationsEvaluated, greaterThan(0));
    });

    test('Live 5-Benchmark V&V Certification Suite passes all 5 analytical & KDS checks', () {
      final report = VvBenchmarkSuite.runAll();
      expect(report.cases.length, equals(5));
      for (final c in report.cases) {
        expect(
          c.passed,
          isTrue,
          reason: '${c.code} (${c.title}) failed: analytical=${c.analyticalValue}, fem=${c.femValue}, err=${c.errorPercent.toStringAsFixed(3)}%',
        );
      }
      expect(report.allPassed, isTrue);
      expect(report.passedCount, equals(5));
    });
  });

  group('Dual-Mode UX Widget Tests (Desktop & Mobile)', () {
    testWidgets('Desktop toggles Pro CAE <-> Easy Mode, interacts with Safe-Zone Heatmap & Auto-Fix, and opens Eng. Lab RSA / VE·V&V', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
      await tester.pumpAndSettle();

      // 0. Verify Auto-Solved status strip & explicit Analyze button on Desktop Pro CAE
      expect(find.textContaining('Auto-Solved ✓'), findsOneWidget);
      expect(find.byKey(const Key('runAnalysisButton')), findsOneWidget);
      await tester.tap(find.byKey(const Key('runAnalysisButton')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Analysis complete'), findsOneWidget);

      // 1. Switch to Easy Mode via 1-tap AppBar toggle
      expect(find.byKey(const Key('experienceModeToggle')), findsOneWidget);
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      // Verify Easy Mode 3-step workspace & interactive 2D Floor Safe-Zone Heatmap
      expect(find.byKey(const Key('floorSafeZoneHeatmap')), findsOneWidget);
      expect(find.textContaining('5F Office · 3F MRI 4.5t'), findsOneWidget);

      // Tap a scenario chip and scroll to 1-Click Auto-Fix card in left ListView
      await tester.tap(find.textContaining('5F Office · 3F MRI 4.5t'));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('1-Click Auto-Fix & Safety Report'),
        find.byType(ListView).first,
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply Fix').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Fix').first);
      await tester.pumpAndSettle();

      // Switch back to Pro CAE Mode via Easy Mode CTA button
      await tester.dragUntilVisible(
        find.text('Open Pro CAE'),
        find.byType(ListView).first,
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Pro CAE'));
      await tester.pumpAndSettle();

      // Verify we are back in Pro CAE Mode and open Engineering Lab -> Modal RSA & VE·V&V tab
      expect(find.text('Eng. Lab'), findsOneWidget);
      await tester.tap(find.text('Eng. Lab'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Modal·Vibration'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.textContaining('Response Spectrum Analysis (RSA'),
        find.descendant(of: find.byType(Dialog), matching: find.byType(ListView)),
        const Offset(0, -240),
      );
      expect(find.textContaining('Response Spectrum Analysis (RSA'), findsOneWidget);

      await tester.tap(find.text('VE·V&V'));
      await tester.pumpAndSettle();
      expect(find.text('Run KDS 41 VE Auto-Design'), findsOneWidget);
      expect(find.text('Run Live V&V Benchmarks (5 Checks)'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
    });

    testWidgets('Mobile (412x915) switches cleanly between Pro CAE and Easy Mode without overflow', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
      await tester.pumpAndSettle();

      // Verify prominent labeled Mobile Analyze button fits without overflow
      expect(find.byKey(const Key('mobileAnalyzeButton')), findsOneWidget);

      // Toggle into Easy Mode on narrow mobile viewport
      expect(find.byKey(const Key('experienceModeToggle')), findsOneWidget);
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.byKey(const Key('floorSafeZoneHeatmap')),
        find.byType(ListView).first,
        const Offset(0, -240),
      );
      expect(find.byKey(const Key('floorSafeZoneHeatmap')), findsOneWidget);

      // Toggle back to Pro CAE Mode
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();
      expect(find.text('3D View'), findsOneWidget);
    });
  });
}
