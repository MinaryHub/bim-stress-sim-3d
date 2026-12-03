import 'package:flutter_test/flutter_test.dart';

import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/ifc_importer.dart';
import 'package:bim_stress_sim/engine/midas_api_client.dart';
import 'package:bim_stress_sim/engine/rust_ffi_solver.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  group('Phase 3 Enterprise Verification (Rust FFI, Q4 Shear Wall, Seismic/Wind, P-Delta, IFC 4.3)', () {
    test('Rust FFI native library loads and matches pure Dart FEM solver to 1e-6 precision', () {
      expect(RustFfiSolver.isAvailable, isTrue);
      expect(RustFfiSolver.abiVersion, greaterThanOrEqualTo(300));

      final cfg = BuildingPresets.rcOffice5F.copyWith(
        loadCombination: LoadCombinationType.ulsSeismicX,
      );
      final rustRes = StructuralFemSolver.solve(cfg, forceDartSolver: false);
      final dartRes = StructuralFemSolver.solve(cfg, forceDartSolver: true);

      expect(rustRes.solverEngineLabel, contains('Rust FFI'));
      expect(dartRes.solverEngineLabel, contains('Dart'));

      expect(rustRes.maxCodeRatio, closeTo(dartRes.maxCodeRatio, 1e-6));
      expect(rustRes.maxDeflectionMm, closeTo(dartRes.maxDeflectionMm, 1e-5));
      expect(
        rustRes.qaQc.totalSupportReactionKN,
        closeTo(dartRes.qaQc.totalSupportReactionKN, 1e-4),
      );
      expect(
        rustRes.qaQc.totalLateralReactionKN,
        closeTo(dartRes.qaQc.totalLateralReactionKN, 1e-4),
      );
    });

    test('KDS 41 17 00 Seismic (Ex/Ey) & Wind (Wx) preserve exact horizontal & vertical equilibrium', () {
      for (final combo in [
        LoadCombinationType.ulsSeismicX,
        LoadCombinationType.ulsSeismicY,
        LoadCombinationType.ulsWindX,
      ]) {
        final cfg = BuildingPresets.steelCommercial4F.copyWith(
          loadCombination: combo,
        );
        final res = StructuralFemSolver.solve(cfg);

        expect(res.qaQc.totalLateralLoadKN, greaterThan(50.0));
        expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));
        expect(
          res.qaQc.lateralEquilibriumErrorPercent,
          lessThan(0.05),
          reason:
              'Lateral equilibrium failed for ${combo.label}: '
              'F=${res.qaQc.totalLateralLoadKN}, R=${res.qaQc.totalLateralReactionKN}',
        );
        expect(res.storyDrifts.length, equals(cfg.stories));
        expect(res.qaQc.maxDriftRatio, greaterThan(0.0));
      }
    });

    test('2D Q4 Shell Core Shear Wall reduces lateral seismic drift by >40% while maintaining equilibrium', () {
      final bareFrame = BuildingPresets.rcOffice5F.copyWith(
        loadCombination: LoadCombinationType.ulsSeismicX,
        shearWalls: const [],
      );
      final withCoreWall = bareFrame.copyWith(
        shearWalls: const [
          ShearWallSpec(
            id: 'SW-CORE',
            label: 'Core Shear Wall X',
            axis: WallAxis.alongX,
            gridLineIndex: 1,
            bayIndex: 1,
            fromFloor: 1,
            toFloor: 5,
            thicknessMm: 300,
          ),
        ],
      );

      final resBare = StructuralFemSolver.solve(bareFrame);
      final resWall = StructuralFemSolver.solve(withCoreWall);

      expect(resWall.qaQc.equilibriumErrorPercent, lessThan(0.01));
      expect(resWall.qaQc.lateralEquilibriumErrorPercent, lessThan(0.05));
      expect(resWall.shearWalls.length, equals(5));
      expect(resWall.shearWalls.first.shearForceKN, greaterThan(100.0));
      // Shear wall must dramatically stiffen lateral story drift
      expect(
        resWall.qaQc.maxDriftRatio,
        lessThan(resBare.qaQc.maxDriftRatio * 0.60),
      );
    });

    test('P-Delta 2nd-order geometric stiffness strictly increases lateral drift vs 1st-order', () {
      final baseCfg = BuildingPresets.steelCommercial4F.copyWith(
        loadCombination: LoadCombinationType.ulsSeismicX,
      );
      final res1st = StructuralFemSolver.solve(
        baseCfg.copyWith(
          lateralConfig: baseCfg.lateralConfig.copyWith(enablePDelta: false),
        ),
      );
      final res2nd = StructuralFemSolver.solve(
        baseCfg.copyWith(
          lateralConfig: baseCfg.lateralConfig.copyWith(enablePDelta: true),
        ),
      );

      expect(res1st.pDeltaApplied, isFalse);
      expect(res2nd.pDeltaApplied, isTrue);
      expect(res2nd.qaQc.maxDriftRatio, greaterThan(res1st.qaQc.maxDriftRatio));
      expect(res2nd.qaQc.lateralEquilibriumErrorPercent, lessThan(0.05));
      expect(res2nd.qaQc.maxPDeltaTheta, greaterThan(0.0));
    });

    test('openBIM IFC 4.3 STEP parser extracts storeys, variable spans, and core shear walls', () {
      final ifc = Ifc43Importer.parseStep(Ifc43Importer.sampleKoreanIfc43);
      expect(ifc.schemaVersion, contains('IFC4X3'));
      expect(ifc.parsedStoreys, equals(5));
      expect(ifc.config.spansX, equals([7.5, 9.0, 7.5]));
      expect(ifc.config.spansY, equals([7.2, 7.2]));
      expect(ifc.config.storyHeights.first, closeTo(5.2, 0.05));
      expect(ifc.config.shearWalls.length, greaterThanOrEqualTo(1));

      final res = StructuralFemSolver.solve(ifc.config);
      expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));
    });

    test('midas Gen NX REST API JSON payload contains valid Assign blocks', () {
      final res = StructuralFemSolver.solve(BuildingPresets.rcOffice5F);
      final bundle = MidasGenApiClient.buildApiBundle(res);
      expect(bundle['/db/matl']['Assign'], isNotEmpty);
      expect(bundle['/db/node']['Assign'].length, equals(res.nodes.length));
      expect(bundle['/db/elem']['Assign'].length, equals(res.members.length));
      expect(bundle['/db/cons']['Assign'], isNotEmpty);
    });

    test('Large-scale 8-story 4x3 bay (1,080+ DOF) solves rapidly via Rust FFI', () {
      final largeCfg = BuildingPresets.rcOffice5F.copyWith(
        spansX: const [7.2, 8.4, 8.4, 7.2],
        spansY: const [7.2, 7.2, 7.2],
        storyHeights: const [5.0, 3.9, 3.9, 3.9, 3.9, 3.9, 3.9, 3.9],
        loadCombination: LoadCombinationType.ulsSeismicX,
      );
      final res = StructuralFemSolver.solve(largeCfg);
      expect(res.nodes.length, equals(5 * 4 * 9)); // 180 nodes = 1,080 DOFs
      expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));
      expect(res.qaQc.lateralEquilibriumErrorPercent, lessThan(0.05));
      expect(res.solveTimeMs, lessThan(1500.0));
    });
  });
}
