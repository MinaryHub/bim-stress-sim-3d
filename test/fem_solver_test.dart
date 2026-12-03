import 'package:flutter_test/flutter_test.dart';
import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/mgt_exporter.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  group('StructuralFemSolver 3D Direct Stiffness Verification', () {
    test('Static vertical equilibrium holds within 0.01% for all presets and combos', () {
      for (final preset in BuildingPresets.all) {
        for (final combo in LoadCombinationType.values) {
          final cfg = preset.copyWith(loadCombination: combo);
          final res = StructuralFemSolver.solve(cfg);

          expect(res.qaQc.gate1TopologyPass, isTrue);
          expect(res.qaQc.gate2LoadsPass, isTrue);
          expect(
            res.qaQc.equilibriumErrorPercent,
            lessThan(0.01),
            reason:
                'Equilibrium failed for ${preset.name} / ${combo.label}: '
                'F=${res.qaQc.totalFactoredLoadKN}, R=${res.qaQc.totalSupportReactionKN}',
          );
          expect(res.qaQc.gate3EquilibriumPass, isTrue);
          expect(res.maxStressRatio, greaterThan(0.05));
          expect(res.maxDeflectionMm, greaterThan(0.01));
          expect(res.criticalMember, isNotNull);
        }
      }
    });

    test('Pinned supports maintain exact vertical equilibrium', () {
      final cfg = BuildingPresets.steelCommercial4F.copyWith(
        supportType: SupportType.pinned,
      );
      final res = StructuralFemSolver.solve(cfg);
      expect(res.qaQc.equilibriumErrorPercent, lessThan(0.01));
      expect(res.maxStressRatio, greaterThan(0.1));
    });

    test('Adding internal equipment point load increases reaction by exact factored P and raises stress', () {
      final baseCfg = BuildingPresets.rcApartment6F.copyWith(
        pointLoads: const [],
        loadCombination: LoadCombinationType.ulsGravity, // L factor = 1.6
      );
      final baseRes = StructuralFemSolver.solve(baseCfg);

      const addedLoadKN = 200.0;
      final loadedCfg = baseCfg.copyWith(
        pointLoads: const [
          PointLoadSpec(
            id: 'TEST-1',
            label: 'Heavy Chiller',
            floor: 3,
            xM: 9.0,
            yM: 3.0,
            loadKN: addedLoadKN,
            isLiveLoad: true,
          ),
        ],
      );
      final loadedRes = StructuralFemSolver.solve(loadedCfg);

      final expectedDeltaR = addedLoadKN * 1.6; // 320 kN
      final actualDeltaR =
          loadedRes.qaQc.totalSupportReactionKN - baseRes.qaQc.totalSupportReactionKN;

      expect(actualDeltaR, closeTo(expectedDeltaR, 0.05));
      expect(loadedRes.maxDeflectionMm, greaterThan(baseRes.maxDeflectionMm));
    });

    test('Upgrading beam section reduces beam bending stress and deflection', () {
      final smallBeamCfg = BuildingPresets.rcOffice5F.copyWith(
        beamXSection: SectionSpec.beamByCode('G-350x550'),
        beamYSection: SectionSpec.beamByCode('G-350x550'),
      );
      final largeBeamCfg = BuildingPresets.rcOffice5F.copyWith(
        beamXSection: SectionSpec.beamByCode('G-500x850'),
        beamYSection: SectionSpec.beamByCode('G-500x850'),
      );

      final resSmall = StructuralFemSolver.solve(smallBeamCfg);
      final resLarge = StructuralFemSolver.solve(largeBeamCfg);

      final maxBeamStressSmall = resSmall.members
          .where((m) => m.role != MemberRole.column)
          .map((m) => m.bendingStressMPa)
          .reduce((a, b) => a > b ? a : b);
      final maxBeamStressLarge = resLarge.members
          .where((m) => m.role != MemberRole.column)
          .map((m) => m.bendingStressMPa)
          .reduce((a, b) => a > b ? a : b);

      expect(maxBeamStressLarge, lessThan(maxBeamStressSmall));
      expect(resLarge.maxDeflectionMm, lessThan(resSmall.maxDeflectionMm));
    });

    test('MidasMgtExporter generates valid MGT command blocks and report', () {
      final res = StructuralFemSolver.solve(BuildingPresets.rcOffice5F);
      final mgt = MidasMgtExporter.generateMgt(res);
      expect(mgt, contains('*UNIT'));
      expect(mgt, contains('*MATERIAL'));
      expect(mgt, contains('*SECTION'));
      expect(mgt, contains('*NODE'));
      expect(mgt, contains('*ELEMENT'));
      expect(mgt, contains('*CONSTRAINT'));
      expect(mgt, contains('*LOADCOMB'));
      expect(mgt, contains('*ENDDATA'));

      final report = MidasMgtExporter.generateEngineeringReport(res);
      expect(report, contains('QA/QC'));
      expect(report, contains('PASS'));
    });
  });
}
