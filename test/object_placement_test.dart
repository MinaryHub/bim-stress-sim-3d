import 'package:flutter_test/flutter_test.dart';

import 'package:bim_stress_sim/engine/fem_solver.dart';
import 'package:bim_stress_sim/engine/object_placement_analyzer.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  group('Placed 3D Object Weight/Size & Threshold Proximity Verification', () {
    test('Placed object preserves 0.01% vertical equilibrium and exact factored weight delta', () {
      final baseCfg = BuildingPresets.rcOffice5F;
      final baseRes = StructuralFemSolver.solve(baseCfg);

      const mri = PlacedObjectSpec(
        id: 'OBJ-MRI',
        name: 'MRI 의료장비',
        floor: 3,
        xM: 11.0,
        yM: 7.2,
        widthM: 2.2,
        depthM: 1.8,
        heightM: 2.1,
        weightKg: 4500,
        isLiveLoad: true,
      );

      final nextCfg = baseCfg.copyWith(placedObjects: [mri]);
      final nextRes = StructuralFemSolver.solve(nextCfg);

      expect(nextRes.qaQc.equilibriumErrorPercent, lessThan(0.01));

      final expectedDeltaKN =
          baseCfg.loadCombination.liveFactor * mri.weightKN;
      final actualDeltaKN = nextRes.qaQc.totalSupportReactionKN -
          baseRes.qaQc.totalSupportReactionKN;
      expect(actualDeltaKN, closeTo(expectedDeltaKN, 0.05));
    });

    test('Smaller footprint with identical weight yields strictly higher punching shear & slab stress', () {
      final baseCfg = BlueprintSpecTemplate.templates[1].config; // S-201 공장동

      const wideObj = PlacedObjectSpec(
        id: 'OBJ-W',
        name: '광폭 장비',
        floor: 3,
        xM: 12.6,
        yM: 8.0,
        widthM: 3.0,
        depthM: 2.0,
        weightKg: 8000,
      );
      const compactObj = PlacedObjectSpec(
        id: 'OBJ-C',
        name: '초소형 고중량 장비',
        floor: 3,
        xM: 12.6,
        yM: 8.0,
        widthM: 0.6,
        depthM: 0.6,
        weightKg: 8000,
      );

      final cfgWide = baseCfg.copyWith(placedObjects: [wideObj]);
      final resWide = StructuralFemSolver.solve(cfgWide);
      final assessWide = ObjectPlacementAnalyzer.assess(
        config: cfgWide,
        currentResult: resWide,
        target: wideObj,
      );

      final cfgCompact = baseCfg.copyWith(placedObjects: [compactObj]);
      final resCompact = StructuralFemSolver.solve(cfgCompact);
      final assessCompact = ObjectPlacementAnalyzer.assess(
        config: cfgCompact,
        currentResult: resCompact,
        target: compactObj,
      );

      expect(
        assessCompact.punchingShearRatio,
        greaterThan(assessWide.punchingShearRatio * 1.8),
      );
      expect(assessCompact.slabStressRatio, greaterThan(assessWide.slabStressRatio));
      expect(
        assessCompact.allowableMaxWeightKg,
        lessThan(assessWide.allowableMaxWeightKg),
      );
    });

    test('Moving object near column reduces beam bending ratio and JSON round-trips placedObjects', () {
      final baseCfg = BlueprintSpecTemplate.templates[3].config; // S-401 symmetric bays
      const midBayObj = PlacedObjectSpec(
        id: 'OBJ-MID',
        name: '프레스 기계',
        floor: 2,
        xM: 13.5, // center of middle X bay (9.0..18.0)
        yM: 4.0, // center of first Y bay (0..8.0)
        widthM: 2.0,
        depthM: 1.6,
        weightKg: 10000,
      );

      final cfgMid = baseCfg.copyWith(placedObjects: [midBayObj]);
      final resMid = StructuralFemSolver.solve(cfgMid);
      final assessMid = ObjectPlacementAnalyzer.assess(
        config: cfgMid,
        currentResult: resMid,
        target: midBayObj,
      );

      final nearCol = ObjectPlacementAnalyzer.nearestColumnPosition(
        baseCfg,
        midBayObj.xM,
        midBayObj.yM,
        midBayObj.widthM,
        midBayObj.depthM,
      );
      final nearObj = midBayObj.copyWith(xM: nearCol.$1, yM: nearCol.$2);
      final cfgNear = baseCfg.copyWith(placedObjects: [nearObj]);
      final resNear = StructuralFemSolver.solve(cfgNear);
      final assessNear = ObjectPlacementAnalyzer.assess(
        config: cfgNear,
        currentResult: resNear,
        target: nearObj,
      );

      final deltaMid =
          assessMid.supportingBeamRatioAfter - assessMid.supportingBeamRatioBefore;
      final deltaNear = assessNear.supportingBeamRatioAfter -
          assessNear.supportingBeamRatioBefore;
      expect(deltaNear, lessThan(deltaMid));
      expect(
        assessNear.supportingBeamRatioAfter,
        lessThan(assessMid.supportingBeamRatioAfter),
      );
      expect(assessMid.allowableMaxWeightKg, greaterThan(1000));

      // Verify JSON serialization round-trip
      final decoded = BuildingConfig.fromJson(cfgNear.toJson());
      expect(decoded.placedObjects.length, equals(1));
      expect(decoded.placedObjects.first.name, equals('프레스 기계'));
      expect(decoded.placedObjects.first.weightKg, closeTo(10000, 1e-6));
    });
  });
}
