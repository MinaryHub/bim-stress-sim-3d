import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'fem_solver.dart';

/// Evaluates how close a placed 3D object (specific floor, weight, footprint size, x/y)
/// pushes the building structure toward its KDS 41 critical threshold (100%),
/// and computes the exact remaining weight margin (kg).
class ObjectPlacementAnalyzer {
  static List<ObjectThresholdAssessment> evaluateAll({
    required BuildingConfig config,
    required SimulationResult currentResult,
  }) {
    return config.placedObjects
        .map(
          (obj) => assess(
            config: config,
            currentResult: currentResult,
            target: obj,
          ),
        )
        .toList();
  }

  static ObjectThresholdAssessment assess({
    required BuildingConfig config,
    required SimulationResult currentResult,
    required PlacedObjectSpec target,
  }) {
    final gx = config.gridX;
    final gy = config.gridY;
    final floor = target.floor.clamp(1, config.stories);

    int findBay(List<double> grid, double coord) {
      final nBays = grid.length - 1;
      for (int i = 0; i < nBays; i++) {
        if (coord <= grid[i + 1] + 1e-6) return i;
      }
      return nBays - 1;
    }

    final bx = findBay(gx, target.xM);
    final by = findBay(gy, target.yM);

    // Solve baseline without this specific object to measure exact delta
    final withoutTarget = config.copyWith(
      placedObjects:
          config.placedObjects.where((o) => o.id != target.id).toList(),
    );
    final baseResult = StructuralFemSolver.solve(withoutTarget);

    // 1. Exact KDS 41 20 00 Punching Shear using real width × depth footprint perimeter
    final combo = config.loadCombination;
    final factor = target.isLiveLoad ? combo.liveFactor : combo.deadFactor;
    final effectiveFactor = factor > 1e-6 ? factor : 1.0;
    final factoredP = factor * target.weightKN;
    final hM = config.slabThicknessMm / 1000.0;
    final dSlab = math.max(hM - 0.03, hM * 0.80);
    final fckSlab =
        config.material.isSteel ? 27.0 : config.material.nominalStrengthMPa;
    final c1 = math.max(target.widthM, target.depthM);
    final c2 = math.max(math.min(target.widthM, target.depthM), 0.1);
    final beta = c1 / c2;
    final vcMPa =
        math.min(0.33, 0.17 * (1.0 + 2.0 / beta)) * math.sqrt(fckSlab);
    final b0 = 2.0 * ((c1 + dSlab) + (c2 + dSlab));
    final phiVnKN = 0.75 * vcMPa * b0 * dSlab * 1000.0;
    final punchingRatio = factoredP / math.max(phiVnKN, 1.0);

    // 2. Slab panel flexural stress & deflection on target bay
    SlabPanelResult? findSlab(SimulationResult res) {
      for (final s in res.slabs) {
        if (s.floor == floor && s.bx == bx && s.by == by) return s;
      }
      return res.slabs.isEmpty ? null : res.slabs.first;
    }

    final slabAfter = findSlab(currentResult);
    final slabBefore = findSlab(baseResult);
    final slabStressAfter = slabAfter?.stressRatio ?? 0.0;
    final slabStressBefore = slabBefore?.stressRatio ?? 0.0;
    final bayShortSpanMm =
        math.min(config.spansX[bx], config.spansY[by]) * 1000.0;
    final slabDeflRatio =
        (slabAfter?.maxDeflectionMm ?? 0.0) / (bayShortSpanMm / 240.0);

    // 3. Supporting beams bordering target bay (4 surrounding beams on target floor)
    final bayX0 = gx[bx];
    final bayX1 = gx[bx + 1];
    final bayY0 = gy[by];
    final bayY1 = gy[by + 1];

    bool isMemberNearBay(SimulationResult res, MemberResult m) {
      if (m.floor != floor) return false;
      final n1 = res.nodes[m.startNodeId];
      final n2 = res.nodes[m.endNodeId];
      final mx = 0.5 * (n1.x + n2.x);
      final my = 0.5 * (n1.y + n2.y);
      return mx >= bayX0 - 0.15 &&
          mx <= bayX1 + 0.15 &&
          my >= bayY0 - 0.15 &&
          my <= bayY1 + 0.15;
    }

    MemberResult? govBeamAfter;
    for (final m in currentResult.members) {
      if (m.role == MemberRole.column) continue;
      if (!isMemberNearBay(currentResult, m)) continue;
      if (govBeamAfter == null || m.codeRatio > govBeamAfter.codeRatio) {
        govBeamAfter = m;
      }
    }
    govBeamAfter ??= currentResult.criticalMember;
    final govBeamTag = govBeamAfter?.tag ?? 'GX1-${floor}F';
    final beamRatioAfter = govBeamAfter?.codeRatio ?? 0.0;
    final beamBeforeMatch = baseResult.members
        .cast<MemberResult?>()
        .firstWhere((m) => m?.tag == govBeamTag, orElse: () => null);
    final beamRatioBefore = beamBeforeMatch?.codeRatio ?? beamRatioAfter;

    // 4. Supporting columns at the 4 corners of target bay (floor below or same floor)
    MemberResult? govColAfter;
    for (final m in currentResult.members) {
      if (m.role != MemberRole.column) continue;
      if (!isMemberNearBay(currentResult, m)) continue;
      if (govColAfter == null || m.codeRatio > govColAfter.codeRatio) {
        govColAfter = m;
      }
    }
    final govColTag = govColAfter?.tag ?? 'C1-${floor}F';
    final colRatioAfter = govColAfter?.codeRatio ?? 0.0;
    final colBeforeMatch = baseResult.members
        .cast<MemberResult?>()
        .firstWhere((m) => m?.tag == govColTag, orElse: () => null);
    final colRatioBefore = colBeforeMatch?.codeRatio ?? colRatioAfter;

    // 5. Governing factor closest to 100% threshold
    final candidates = <(double, String, String)>[
      (
        punchingRatio,
        'punching',
        tr('Slab Punching Shear', '슬래브 펀칭전단 (관통파괴)'),
      ),
      (
        slabStressAfter,
        'slab',
        tr('Local Slab Flexure & Bearing', '슬래브 국부 휨·면압'),
      ),
      (
        beamRatioAfter,
        'beam',
        tr('Supporting Beam ($govBeamTag)', '지지 보 강도 ($govBeamTag)'),
      ),
      (
        colRatioAfter,
        'column',
        tr('Supporting Column PMM ($govColTag)', '지지 기둥 PMM ($govColTag)'),
      ),
    ];
    candidates.sort((a, b) => b.$1.compareTo(a.$1));
    final governingRatio = candidates.first.$1;
    final governingKey = candidates.first.$2;
    final governingLabel = candidates.first.$3;

    // 6. Fast exact allowable maximum weight (kg) to reach 100% threshold
    double limitWeightFromSlope(double before, double after) {
      if (before >= 1.0) return 0.0;
      final delta = after - before;
      if (delta <= 1e-6 || target.weightKg <= 1e-6) return 1e9;
      return target.weightKg * ((1.0 - before) / delta);
    }

    final maxPunchKg = phiVnKN / (effectiveFactor * 0.00980665);
    final maxSlabKg = limitWeightFromSlope(slabStressBefore, slabStressAfter);
    final maxBeamKg = limitWeightFromSlope(beamRatioBefore, beamRatioAfter);
    final maxColKg = limitWeightFromSlope(colRatioBefore, colRatioAfter);

    final rawAllowableKg = math.min(
      math.min(maxPunchKg, maxSlabKg),
      math.min(maxBeamKg, maxColKg),
    );
    final allowableMaxWeightKg =
        rawAllowableKg.isFinite ? rawAllowableKg.clamp(0.0, 200000.0) : 0.0;

    // 7. Actionable engineering advice tailored to governing mode
    final designLiveRatio =
        target.contactPressureKNm2 / math.max(config.liveLoadKNm2, 0.5);
    final String advice;
    if (governingRatio > 1.0) {
      if (governingKey == 'punching') {
        advice = tr(
          'Small footprint exceeds slab punching shear threshold. Add a wider steel spreader plate underneath or increase slab thickness.',
          '접지 면적이 작아 슬래브 관통(펀칭) 위험이 임계치를 초과했습니다. 하부 강재 하중분산판으로 사이즈를 키우거나 슬래브 두께를 보강하세요.',
        );
      } else if (governingKey == 'slab') {
        advice = tr(
          'Local slab flexural stress exceeds the limit. Relocate near a column/beam intersection or add a spreader plate.',
          '슬래브 국부 휨응력이 임계치를 초과했습니다. 사물을 기둥/보 교차부 인접 위치로 이동하거나 하중분산판을 적용하세요.',
        );
      } else if (governingKey == 'beam') {
        advice = tr(
          'Supporting beam ($govBeamTag) exceeds capacity. Upgrade the beam section or relocate directly adjacent to a column.',
          '하부 지지 보($govBeamTag)가 임계치를 초과했습니다. 보 단면을 보강하거나 기둥 바로 인접부로 재배치하세요.',
        );
      } else {
        advice = tr(
          'Supporting column ($govColTag) axial/PMM exceeds capacity. Relocate to a lower floor or strengthen the column section.',
          '하부 기둥($govColTag) 축력·PMM이 임계치를 초과했습니다. 저층부 배치 또는 기둥 단면 보강을 검토하세요.',
        );
      }
    } else if (governingRatio >= 0.80) {
      advice = tr(
        '${(100.0 - governingRatio * 100.0).toStringAsFixed(1)}% margin left to threshold (100%). Shifting closer to a column or enlarging footprint is recommended.',
        '임계치(100%)까지 여유가 ${(100.0 - governingRatio * 100.0).toStringAsFixed(1)}% 남았습니다. 기둥 인접부 배치 또는 접지 면적 확대를 권장합니다.',
      );
    } else {
      advice = tr(
        'Safe structural margin secured at ${floor}F (max allowable ~${(allowableMaxWeightKg / 1000.0).toStringAsFixed(1)} t).',
        '현재 층($floor F) 및 배치 위치에서 임계치 대비 안전한 여유를 확보했습니다. (최대 약 ${(allowableMaxWeightKg / 1000.0).toStringAsFixed(1)}톤까지 허용)',
      );
    }

    return ObjectThresholdAssessment(
      object: target,
      bayX: bx,
      bayY: by,
      punchingShearRatio: punchingRatio,
      punchingCapacityKN: phiVnKN,
      factoredObjectLoadKN: factoredP,
      slabStressRatio: slabStressAfter,
      slabStressBeforeRatio: slabStressBefore,
      designLiveLoadRatio: designLiveRatio,
      supportingBeamTag: govBeamTag,
      supportingBeamRatioBefore: beamRatioBefore,
      supportingBeamRatioAfter: beamRatioAfter,
      supportingColumnTag: govColTag,
      supportingColumnRatioBefore: colRatioBefore,
      supportingColumnRatioAfter: colRatioAfter,
      deflectionRatioAfter: slabDeflRatio,
      governingRatio: governingRatio,
      governingFactorLabel: governingLabel,
      allowableMaxWeightKg: allowableMaxWeightKg,
      engineeringAdvice: advice,
    );
  }

  /// Finds an optimal position snapped to the nearest interior structural column
  /// (minimizing both beam bending and shear by transferring load directly to column axial support).
  static (double xM, double yM) nearestColumnPosition(
    BuildingConfig config,
    double xM,
    double yM,
    double widthM,
    double depthM,
  ) {
    final gx = config.gridX;
    final gy = config.gridY;
    final hasInterior = gx.length > 2 && gy.length > 2;
    double bestX = gx.first;
    double bestY = gy.first;
    double bestDist = double.infinity;

    for (int ix = 0; ix < gx.length; ix++) {
      for (int iy = 0; iy < gy.length; iy++) {
        if (hasInterior &&
            (ix == 0 ||
                ix == gx.length - 1 ||
                iy == 0 ||
                iy == gy.length - 1)) {
          continue;
        }
        final cx = gx[ix];
        final cy = gy[iy];
        final d = math.pow(cx - xM, 2) + math.pow(cy - yM, 2);
        if (d < bestDist) {
          bestDist = d.toDouble();
          bestX = cx;
          bestY = cy;
        }
      }
    }

    final safeX = bestX.clamp(0.0, config.totalWidthX).toDouble();
    final safeY = bestY.clamp(0.0, config.totalDepthY).toDouble();
    return (safeX, safeY);
  }
}
