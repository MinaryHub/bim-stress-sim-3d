import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/engine/app_l10n.dart';
import 'package:bim_stress_sim/engine/async_solver_pipeline.dart';
import 'package:bim_stress_sim/engine/engineer_handoff_packager.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/fiber_pmm_and_src_checker.dart';
import 'package:bim_stress_sim/engine/object_placement_analyzer.dart';
import 'package:bim_stress_sim/engine/plain_language_explainer.dart';
import 'package:bim_stress_sim/engine/rust_ffi_solver.dart';
import 'package:bim_stress_sim/engine/smart_auto_fixer.dart';
import 'package:bim_stress_sim/engine/smart_building_estimator.dart';
import 'package:bim_stress_sim/main.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  setUp(() => AppL10n.setLang(AppLang.en));
  tearDown(() => AppL10n.setLang(AppLang.en));

  group('Step A: Native Rust Multi-RHS Cholesky (ABI 420) & All-Combo Safe-Zone', () {
    test('RustFfiSolver ABI 420 solveBandedSpdMultiRhs matches Dart single-factorization multi-RHS to 1e-9', () {
      const n = 8;
      const bw = 3;
      final band = Float64List(n * bw);
      for (int i = 0; i < n; i++) {
        band[i * bw + 0] = 10.0 + i;
        if (i + 1 < n) band[i * bw + 1] = -2.0;
        if (i + 2 < n) band[i * bw + 2] = 0.5;
      }
      const m = 4;
      final rhsList = List<Float64List>.generate(m, (r) {
        final v = Float64List(n);
        for (int i = 0; i < n; i++) {
          v[i] = (r + 1) * (i + 1.5);
        }
        return v;
      });

      final dartBatch = StructuralFemSolver.solveMultiRhsBanded(
        Float64List.fromList(band),
        rhsList,
        n,
        bw,
        forceDart: true,
      );
      expect(dartBatch.length, equals(m));

      if (RustFfiSolver.isAvailable && RustFfiSolver.hasMultiRhs) {
        expect(RustFfiSolver.abiVersion, greaterThanOrEqualTo(420));
        final rustBatch = RustFfiSolver.solveBandedSpdMultiRhs(
          Float64List.fromList(band),
          rhsList,
          n,
          bw,
        );
        expect(rustBatch, isNotNull);
        expect(rustBatch!.length, equals(m));
        for (int r = 0; r < m; r++) {
          for (int i = 0; i < n; i++) {
            expect((rustBatch[r][i] - dartBatch[r][i]).abs(), lessThan(1e-9));
          }
        }
      }
    });

    test('FloorSafeZoneMap accounts for dynamicImpactFactor and All-Combo (LC1~LC7) envelope', () {
      final cfg = BuildingPresets.rcOffice5F;
      final baseRes = StructuralFemSolver.solve(cfg);

      final staticGravityMap = SmartAutoFixer.computeFloorSafeZoneMap(
        config: cfg,
        baseResult: baseRes,
        floor: 3,
        weightKg: 5500,
        widthM: 1.6,
        depthM: 1.6,
        dynamicImpactFactor: 1.0,
        includeAllCombosEnvelope: false,
        nx: 8,
        ny: 6,
      );

      final dynamicEnvelopeMap = SmartAutoFixer.computeFloorSafeZoneMap(
        config: cfg,
        baseResult: baseRes,
        floor: 3,
        weightKg: 5500,
        widthM: 1.6,
        depthM: 1.6,
        dynamicImpactFactor: 1.35,
        includeAllCombosEnvelope: true,
        nx: 8,
        ny: 6,
      );

      expect(dynamicEnvelopeMap.bestSafeRatio, greaterThan(staticGravityMap.bestSafeRatio));
      expect(
        dynamicEnvelopeMap.safeAreaPercent,
        lessThanOrEqualTo(staticGravityMap.safeAreaPercent),
      );
    });
  });

  group('Step B: Smart Building Estimator, Uncertainty Band, Equipment Arrays & Load-Path', () {
    test('SmartBuildingEstimator infers valid KBC/KDS BIM models and conservative uncertainty band', () {
      final legacyClinic = SmartBuildingEstimator.estimateBuilding(
        era: BuildingEra.pre2005,
        use: SimpleBuildingUse.retailClinic,
        areaTier: FloorAreaTier.small,
        stories: 4,
      );
      final modernFactory = SmartBuildingEstimator.estimateBuilding(
        era: BuildingEra.kds2016Plus,
        use: SimpleBuildingUse.knowledgeFactory,
        areaTier: FloorAreaTier.large,
        stories: 6,
      );

      expect(legacyClinic.material.code, equals('CONC-C24'));
      expect(modernFactory.system, equals(StructuralSystem.src));
      expect(modernFactory.shearWalls, isNotEmpty);

      final obj = PlacedObjectPresets.catalog.first.copyWith(
        floor: 3,
        xM: legacyClinic.totalWidthX * 0.5,
        yM: legacyClinic.totalDepthY * 0.5,
        weightKg: 4800,
      );
      final withObj = legacyClinic.copyWith(placedObjects: [obj]);
      final res = StructuralFemSolver.solve(withObj);
      expect(res.qaQc.gate3EquilibriumPass, isTrue);

      final assess = ObjectPlacementAnalyzer.evaluateAll(
        config: withObj,
        currentResult: res,
      );
      final plain = PlainLanguageExplainer.explain(
        result: res,
        objectAssessments: assess,
      );
      final band = SmartBuildingEstimator.evaluateUncertaintyBand(
        withObj,
        res,
        plain,
      );

      expect(band.conservativeMaxRatio, greaterThanOrEqualTo(band.standardMaxRatio - 1e-6));
      expect(band.conservativeScore, lessThanOrEqualTo(band.standardScore));
      expect(band.summaryText, isNotEmpty);
    });

    test('Multi-equipment arrays and 3D tributary load-path transfers preserve exact static shares', () {
      final base = BuildingPresets.rcOffice5F;
      final racks = SmartBuildingEstimator.generateEquipmentArray(
        config: base,
        preset: EquipmentArrayPreset.serverRackRow4,
        floor: 3,
      );
      expect(racks.length, equals(4));

      final forkliftArr = SmartBuildingEstimator.generateEquipmentArray(
        config: base,
        preset: EquipmentArrayPreset.forkliftWithPallets,
        floor: 2,
      );
      expect(forkliftArr.length, equals(3));
      expect(forkliftArr.first.dynamicImpactFactor, closeTo(1.35, 1e-6));
      expect(
        forkliftArr.first.effectiveWeightKg,
        closeTo(forkliftArr.first.weightKg * 1.35, 1e-6),
      );

      final cfg = base.copyWith(placedObjects: forkliftArr);
      final transfers = SmartBuildingEstimator.computeLoadPathTransfers(cfg);
      expect(transfers.length, equals(3));

      for (final trf in transfers) {
        final beamSum =
            trf.shareBeamX0 + trf.shareBeamX1 + trf.shareBeamY0 + trf.shareBeamY1;
        final colSum = trf.cornerColumnShares.fold<double>(0.0, (a, b) => a + b);
        expect(beamSum, closeTo(1.0, 1e-9));
        expect(colSum, closeTo(1.0, 1e-9));
      }
    });
  });

  group('Step C: 24-Fiber RC P-M-M, KDS 41 30 20 SRC, Eccentric Punching & Advanced Kinematics', () {
    test('24-Fiber RC Column P-M-M curve & KDS 41 30 20 SRC Composite check work accurately', () {
      final curve = FiberPmmAnalyzer.generateRcFiberCurve(
        widthM: 0.60,
        depthM: 0.60,
        fckMPa: 27.0,
        rebarRatio: 0.016,
      );
      expect(curve.design.length, greaterThan(20));
      final maxPhiMn = curve.design
          .map((p) => p.momentKNm)
          .reduce((a, b) => a > b ? a : b);
      expect(curve.phiPnMaxKN, greaterThan(4000.0));
      expect(maxPhiMn, greaterThan(300.0));

      // SRC building end-to-end solve
      final srcCfg = SmartBuildingEstimator.estimateBuilding(
        era: BuildingEra.kds2016Plus,
        use: SimpleBuildingUse.knowledgeFactory,
        areaTier: FloorAreaTier.medium,
        stories: 5,
      );
      final srcRes = StructuralFemSolver.solve(srcCfg);
      expect(srcRes.qaQc.gate3EquilibriumPass, isTrue);
      final firstCol =
          srcRes.members.firstWhere((m) => m.role == MemberRole.column);
      expect(firstCol.codeCheck.governingMode, contains('SRC'));
      final diag = FiberPmmAnalyzer.buildDiagramForMember(
        config: srcCfg,
        member: firstCol,
      );
      expect(diag.codeClause, contains('KDS 41 30 20'));
    });

    test('EccentricPunchingShearChecker increases peak shear stress under unbalanced moment transfer', () {
      final concentric = EccentricPunchingShearChecker.evaluate(
        factoredLoadKN: 120.0,
        widthM: 1.2,
        depthM: 1.2,
        slabThicknessMm: 180.0,
        fckMPa: 24.0,
        eccentricityM: 0.0,
      );
      final eccentric = EccentricPunchingShearChecker.evaluate(
        factoredLoadKN: 120.0,
        widthM: 1.2,
        depthM: 1.2,
        slabThicknessMm: 180.0,
        fckMPa: 24.0,
        eccentricityM: 0.28,
      );
      expect(concentric.eccentricShearStressMPa, closeTo(0.0, 1e-9));
      expect(eccentric.eccentricShearStressMPa, greaterThan(0.02));
      expect(
        eccentric.peakShearStressMPa,
        closeTo(
          eccentric.directShearStressMPa + eccentric.eccentricShearStressMPa,
          1e-9,
        ),
      );
      expect(eccentric.utilizationRatio, greaterThan(concentric.utilizationRatio));
    });

    test('RC T-Beam Flange, Rigid End Zone, and Rigid Diaphragm stiffen response while keeping 0.00% equilibrium', () {
      final baseGravity = BuildingPresets.rcOffice5F.copyWith(shearWalls: const []);
      final tBeamGravity = baseGravity.copyWith(
        lateralConfig: baseGravity.lateralConfig.copyWith(enableTBeamFlange: true),
      );
      final resBase = StructuralFemSolver.solve(baseGravity);
      final resTBeam = StructuralFemSolver.solve(tBeamGravity);

      expect(resTBeam.maxDeflectionMm, lessThan(resBase.maxDeflectionMm));
      expect(resTBeam.qaQc.equilibriumErrorPercent, lessThan(0.01));

      final seismicBase = baseGravity.copyWith(
        loadCombination: LoadCombinationType.ulsSeismicX,
      );
      final seismicEnhanced = seismicBase.copyWith(
        lateralConfig: seismicBase.lateralConfig.copyWith(
          enableTBeamFlange: true,
          rigidZoneFactor: 0.75,
          enableRigidDiaphragm: true,
        ),
      );
      final resSeisBase = StructuralFemSolver.solve(seismicBase);
      final resSeisEnh = StructuralFemSolver.solve(seismicEnhanced);

      expect(resSeisEnh.qaQc.maxDriftRatio, lessThan(resSeisBase.qaQc.maxDriftRatio));
      expect(resSeisEnh.qaQc.equilibriumErrorPercent, lessThan(0.01));
      expect(resSeisEnh.qaQc.lateralEquilibriumErrorPercent, lessThan(0.05));

      // Continuous x/L Force Probe & Calculation Sheet
      final crit = resSeisEnh.criticalMember!;
      final p0 = MemberDiagramProbe.probeAt(crit, 0.0);
      final pMid = MemberDiagramProbe.probeAt(crit, 0.5);
      final p1 = MemberDiagramProbe.probeAt(crit, 1.0);
      expect(pMid.xM, closeTo(crit.lengthM * 0.5, 1e-6));
      expect(p0.xM, equals(0.0));
      expect(p1.xM, closeTo(crit.lengthM, 1e-6));

      final sheet = MemberDiagramProbe.generateTraceableCalculationSheet(
        resSeisEnh,
        focusMember: crit,
      );
      expect(sheet, contains('KDS 41 Structural Engineering Calculation Sheet'));
      expect(sheet, contains(crit.tag));
    });
  });

  group('Collaborative Bridge: 5-File Engineer Hand-off .zip & OpenBIM IFC4x3', () {
    test('EngineerHandoffPackager bundles PDF + KDS Calc + Midas .mgt + IFC4x3 + .bims into valid PKZIP', () async {
      final obj = PlacedObjectPresets.catalog.first.copyWith(
        floor: 3,
        xM: 7.5,
        yM: 7.0,
        dynamicImpactFactor: 1.25,
      );
      final cfg = BuildingPresets.rcOffice5F.copyWith(placedObjects: [obj]);
      final res = StructuralFemSolver.solve(cfg);
      final assess = ObjectPlacementAnalyzer.evaluateAll(
        config: cfg,
        currentResult: res,
      );
      final plain = PlainLanguageExplainer.explain(
        result: res,
        objectAssessments: assess,
      );

      final ifcText = Ifc43Exporter.generateIfcStep(cfg);
      expect(ifcText, contains("FILE_SCHEMA(('IFC4X3'));"));
      expect(ifcText, contains('IFCCOLUMN('));
      expect(ifcText, contains('IFCBEAM('));
      expect(ifcText, contains('IFCSLAB('));
      expect(ifcText, contains('IFCBUILDINGELEMENTPROXY('));

      final zipBytes = await AsyncSolverPipeline.buildEngineerPackageZipAsync(
        result: res,
        objectAssessments: assess,
        plainReport: plain,
      );
      // PK\x03\x04 signature
      expect(zipBytes.length, greaterThan(2000));
      expect(zipBytes[0], equals(0x50));
      expect(zipBytes[1], equals(0x4B));

      final entries = PureDartZipWriter.listEntryFileNames(zipBytes);
      expect(
        entries,
        containsAll(<String>[
          '01_Executive_Safety_Report_A4.pdf',
          '02_KDS41_Detailed_Calculation_Sheet.md',
          '03_Midas_Gen_Model.mgt',
          '04_OpenBIM_Model_IFC4x3.ifc',
          '05_BIM_StressSim_Project.bims.json',
        ]),
      );
    });
  });

  group('Responsive UI Integration: Desktop (1440x900) & Mobile (412x915)', () {
    testWidgets('Desktop Easy Mode Smart Estimator + Equipment Array + Pro P-M Probe Dialog work cleanly', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const BimStressSimApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Open P-M & Force Probe Dialog from Pro Mode Results Panel
      final openProbeBtn = find.byKey(const Key('resultsOpenPmmProbeButton'));
      expect(openProbeBtn, findsOneWidget);
      await tester.ensureVisible(openProbeBtn);
      await tester.tap(openProbeBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pmmInteractionChart')), findsOneWidget);

      // Switch to Tab 1: Force Probe
      await tester.tap(find.text('Force Probe'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('memberProbeSlider')), findsOneWidget);

      // Switch to Tab 2: Traceable KDS 41 Calculation Sheet
      await tester.tap(find.text('Calc Sheet'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('KDS 41 Structural Engineering Calculation Sheet'),
        findsWidgets,
      );

      // Close dialog
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      // Switch to Easy Mode
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      // Toggle 10-Sec Smart Building Estimator and apply
      final estToggle = find.byKey(const Key('toggleSmartEstimatorButton'));
      expect(estToggle, findsOneWidget);
      await tester.tap(estToggle);
      await tester.pumpAndSettle();

      final applyEst = find.byKey(const Key('applySmartEstimatorButton'));
      await tester.ensureVisible(applyEst);
      await tester.pumpAndSettle();
      await tester.tap(applyEst);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('uncertaintySafetyBandCard')), findsOneWidget);

      // Tap Multi-Equipment Array (Forklift + 2 Pallets)
      final forkChip = find.byKey(const Key('equipArray_forkliftWithPallets'));
      await tester.ensureVisible(forkChip);
      await tester.pumpAndSettle();
      await tester.tap(forkChip);
      await tester.pumpAndSettle();

      // Verify 1-Click Engineer Review Package (.zip) button exists in Step 3
      final zipBtn = find.byKey(const Key('easyExportEngineerZipButton'));
      await tester.ensureVisible(zipBtn);
      await tester.pumpAndSettle();
      expect(zipBtn, findsOneWidget);
    });

    testWidgets('Mobile 412x915 Easy Mode Smart Estimator renders with zero overflow', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const BimStressSimApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Switch to Easy Mode on 412px mobile viewport
      await tester.tap(find.byKey(const Key('experienceModeToggle')));
      await tester.pumpAndSettle();

      final estToggle = find.byKey(const Key('toggleSmartEstimatorButton'));
      await tester.ensureVisible(estToggle);
      await tester.pumpAndSettle();
      await tester.tap(estToggle);
      await tester.pumpAndSettle();

      final applyEst = find.byKey(const Key('applySmartEstimatorButton'));
      await tester.ensureVisible(applyEst);
      await tester.pumpAndSettle();
      await tester.tap(applyEst);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('uncertaintySafetyBandCard')), findsOneWidget);
    });
  });
}
