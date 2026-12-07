import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'fem_solver.dart';
import 'object_placement_analyzer.dart';

/// All-Combination KDS 41 Envelope Solver, Equipment Moving Load Path Simulator,
/// and Multi-Object Clearance/Collision Checker.
class EnvelopeAndPathAnalyzer {
  /// Runs all 7 KDS 41 Load Combinations (LC1~LC7) and builds a per-member governing envelope.
  static EnvelopeAnalysisResult solveAllCombosEnvelope(BuildingConfig config) {
    final entries = <ComboEnvelopeEntry>[];
    final memberMaxRatio = <String, double>{};
    final memberGoverningCombo = <String, String>{};
    final overstressedIds = <String>{};

    ComboEnvelopeEntry? worstEntry;
    double worstDefMm = 0.0;
    double worstDrift = 0.0;

    for (final combo in LoadCombinationType.values) {
      final res = StructuralFemSolver.solve(
        config.copyWith(loadCombination: combo),
      );
      final shortCode = combo.label.split(':').first.trim();

      MemberResult? critMember;
      for (final m in res.members) {
        if (critMember == null || m.codeRatio > critMember.codeRatio) {
          critMember = m;
        }
        final prev = memberMaxRatio[m.tag] ?? -1.0;
        if (m.codeRatio > prev) {
          memberMaxRatio[m.tag] = m.codeRatio;
          memberGoverningCombo[m.tag] = shortCode;
        }
        if (m.codeRatio > 1.0) {
          overstressedIds.add(m.tag);
        }
      }

      final entry = ComboEnvelopeEntry(
        combo: combo,
        shortCode: shortCode,
        maxCodeRatio: res.maxCodeRatio,
        maxDeflectionMm: res.maxDeflectionMm,
        maxDriftRatio: res.qaQc.maxDriftRatio,
        overstressedCount: res.qaQc.overstressedMemberCount,
        criticalMemberId: critMember?.tag ?? '-',
      );
      entries.add(entry);

      if (worstEntry == null || entry.maxCodeRatio > worstEntry.maxCodeRatio) {
        worstEntry = entry;
      }
      if (entry.maxDeflectionMm > worstDefMm) {
        worstDefMm = entry.maxDeflectionMm;
      }
      if (entry.maxDriftRatio > worstDrift) {
        worstDrift = entry.maxDriftRatio;
      }
    }

    return EnvelopeAnalysisResult(
      entries: entries,
      governingCombo: worstEntry!,
      memberMaxRatio: memberMaxRatio,
      memberGoverningCombo: memberGoverningCombo,
      worstCodeRatio: worstEntry.maxCodeRatio,
      worstDeflectionMm: worstDefMm,
      worstDriftRatio: worstDrift,
      totalUniqueOverstressed: overstressedIds.length,
    );
  }

  /// Evaluates structural safety at every step along an equipment rigging / moving path
  /// from entry point to final destination on the target floor.
  static MovingPathAnalysisResult analyzeMovingPath({
    required BuildingConfig config,
    required PlacedObjectSpec object,
    required List<PathWaypoint> waypoints,
    List<SlabOpening> openings = const [],
    int sampleSteps = 10,
  }) {
    final pts = waypoints.length >= 2
        ? waypoints
        : [
            PathWaypoint(xM: 1.2, yM: 1.2, label: '반입구'),
            PathWaypoint(xM: object.xM, yM: object.yM, label: '설치 위치'),
          ];

    // Compute cumulative polyline segment lengths
    final segLens = <double>[];
    double totalLen = 0.0;
    for (int i = 0; i < pts.length - 1; i++) {
      final dx = pts[i + 1].xM - pts[i].xM;
      final dy = pts[i + 1].yM - pts[i].yM;
      final d = math.sqrt(dx * dx + dy * dy);
      segLens.add(d);
      totalLen += d;
    }

    final floorOpenings = openings
        .where((o) => o.floor == 0 || o.floor == object.floor)
        .toList();

    // Precompute baseline without this object
    final withoutObj = config.copyWith(
      placedObjects: config.placedObjects
          .where((o) => o.id != object.id)
          .toList(),
    );

    final nSteps = sampleSteps.clamp(4, 24);
    final stepResults = <MovingPathStepResult>[];

    for (int s = 0; s <= nSteps; s++) {
      final targetDist = totalLen * (s / nSteps);
      final pos = _samplePolyline(pts, segLens, targetDist);
      final movedObj = object.copyWith(xM: pos.$1, yM: pos.$2);

      // Check if footprint intersects any slab opening
      bool hitsOpening = false;
      for (final op in floorOpenings) {
        if (op.distanceToEdge(pos.$1, pos.$2) <
            math.min(object.widthM, object.depthM) * 0.4) {
          hitsOpening = true;
          break;
        }
      }

      // Fast local structural evaluation at this moving step
      final steppedConfig = withoutObj.copyWith(
        placedObjects: [...withoutObj.placedObjects, movedObj],
      );
      final steppedRes = StructuralFemSolver.solve(steppedConfig);
      final eval = ObjectPlacementAnalyzer.assess(
        config: steppedConfig,
        currentResult: steppedRes,
        target: movedObj,
      );

      final pct = hitsOpening
          ? math.max(135.0, eval.proximityPercent)
          : eval.proximityPercent;

      stepResults.add(
        MovingPathStepResult(
          stepIndex: s,
          distanceFromStartM: targetDist,
          xM: pos.$1,
          yM: pos.$2,
          thresholdPercent: pct,
          slabBendingRatio: eval.slabStressRatio,
          punchingShearRatio: eval.punchingShearRatio,
          beamRatio: eval.supportingBeamRatioAfter,
          insideOpening: hitsOpening,
        ),
      );
    }

    MovingPathStepResult crit = stepResults.first;
    for (final st in stepResults) {
      if (st.thresholdPercent > crit.thresholdPercent) {
        crit = st;
      }
    }
    final allSafe = stepResults.every((s) => !s.isDanger);

    final engSummary = crit.insideOpening
        ? tr(
            'Path at ${crit.distanceFromStartM.toStringAsFixed(1)}m (${crit.xM.toStringAsFixed(1)}, ${crit.yM.toStringAsFixed(1)}m) intersects a slab opening.',
            '경로 ${crit.distanceFromStartM.toStringAsFixed(1)}m 지점(${crit.xM.toStringAsFixed(1)}, ${crit.yM.toStringAsFixed(1)}m)이 슬래브 개구부와 간섭합니다.',
          )
        : tr(
            'Total path ${totalLen.toStringAsFixed(1)}m — peak threshold ${crit.thresholdPercent.toStringAsFixed(1)}% at ${crit.distanceFromStartM.toStringAsFixed(1)}m (Punching ${(crit.punchingShearRatio * 100).toStringAsFixed(0)}% / Beam ${(crit.beamRatio * 100).toStringAsFixed(0)}%)',
            '총 이동거리 ${totalLen.toStringAsFixed(1)}m 중 최대 임계치 ${crit.thresholdPercent.toStringAsFixed(1)}% (${crit.distanceFromStartM.toStringAsFixed(1)}m 지점, 펀칭 ${(crit.punchingShearRatio * 100).toStringAsFixed(0)}% / 보 ${(crit.beamRatio * 100).toStringAsFixed(0)}%)',
          );

    String plainVerdict;
    if (crit.insideOpening) {
      plainVerdict = tr(
        'Danger: Rigging path crosses a stairwell/slab opening! Reroute around the opening.',
        '위험: 장비 이동 경로가 계단실·개구부(구멍)를 지나갑니다! 반드시 개구부를 우회하는 경로로 옮기세요.',
      );
    } else if (!allSafe) {
      plainVerdict = tr(
        'Danger: Mid-transit load at ${crit.distanceFromStartM.toStringAsFixed(1)}m reaches ${crit.thresholdPercent.toStringAsFixed(0)}% (over limit). Route along column lines or lay temporary steel plates.',
        '위험: 최종 위치보다 옮기는 도중(${crit.distanceFromStartM.toStringAsFixed(1)}m 지점, 바닥 중앙부)에서 힘이 ${crit.thresholdPercent.toStringAsFixed(0)}%로 한계를 넘습니다. 기둥 쪽 벽면을 따라 이동하거나 이동식 철판(하중분산판)을 깔고 옮기세요.',
      );
    } else if (crit.isCaution) {
      plainVerdict = tr(
        'Caution: Entire path is passable, peaking at ${crit.thresholdPercent.toStringAsFixed(0)}% at ${crit.distanceFromStartM.toStringAsFixed(1)}m. Move slowly over protective steel/plywood sheets.',
        '주의: 반입 경로 전체는 통과 가능하지만 ${crit.distanceFromStartM.toStringAsFixed(1)}m 지점에서 한계의 ${crit.thresholdPercent.toStringAsFixed(0)}%까지 올라갑니다. 천천히 이동하고 바퀴 밑에 합판·강판을 깔면 더 안전합니다.',
      );
    } else {
      plainVerdict = tr(
        'Safe: All ${totalLen.toStringAsFixed(1)}m from loading dock to final spot are safe (peak ${crit.thresholdPercent.toStringAsFixed(0)}%).',
        '안전: 반입구에서 최종 설치 위치까지 ${totalLen.toStringAsFixed(1)}m 전 구간(최대 ${crit.thresholdPercent.toStringAsFixed(0)}%) 모두 안전하게 이동할 수 있습니다.',
      );
    }

    return MovingPathAnalysisResult(
      objectName: object.name,
      floor: object.floor,
      weightKg: object.weightKg,
      totalPathLengthM: totalLen,
      steps: stepResults,
      criticalStep: crit,
      isEntirePathSafe: allSafe,
      engineeringSummary: engSummary,
      plainLanguageVerdict: plainVerdict,
    );
  }

  /// Checks pairwise clearance / overlap between all placed objects on the same floor.
  static List<ObjectClearanceWarning> checkObjectClearances(
    List<PlacedObjectSpec> objects, {
    double minRecommendedClearanceM = 0.6,
  }) {
    final warnings = <ObjectClearanceWarning>[];
    for (int i = 0; i < objects.length; i++) {
      for (int j = i + 1; j < objects.length; j++) {
        final a = objects[i];
        final b = objects[j];
        if (a.floor != b.floor) continue;

        final gapX = (a.xM - b.xM).abs() - (a.widthM + b.widthM) * 0.5;
        final gapY = (a.yM - b.yM).abs() - (a.depthM + b.depthM) * 0.5;
        final edgeClearance = math.max(gapX, gapY);

        if (edgeClearance < 0.0) {
          warnings.add(
            ObjectClearanceWarning(
              objectAId: a.id,
              objectAName: a.name,
              objectBId: b.id,
              objectBName: b.name,
              floor: a.floor,
              edgeClearanceM: edgeClearance,
              isOverlapping: true,
              message: tr(
                '${a.floor}F "${a.name}" and "${b.name}" footprints overlap! Separate their positions.',
                '${a.floor}층 "${a.name}"와 "${b.name}"의 설치 영역이 서로 겹칩니다! 위치를 분리해주세요.',
              ),
            ),
          );
        } else if (edgeClearance < minRecommendedClearanceM) {
          warnings.add(
            ObjectClearanceWarning(
              objectAId: a.id,
              objectAName: a.name,
              objectBId: b.id,
              objectBName: b.name,
              floor: a.floor,
              edgeClearanceM: edgeClearance,
              isOverlapping: false,
              message: tr(
                '${a.floor}F "${a.name}"–"${b.name}" clearance ${edgeClearance.toStringAsFixed(2)}m (< ${minRecommendedClearanceM.toStringAsFixed(1)}m recommended — load superposition risk)',
                '${a.floor}층 "${a.name}"–"${b.name}" 이격거리 ${edgeClearance.toStringAsFixed(2)}m (권장 ${minRecommendedClearanceM.toStringAsFixed(1)}m 미만 — 중첩 하중 주의)',
              ),
            ),
          );
        }
      }
    }
    return warnings;
  }

  static (double, double) _samplePolyline(
    List<PathWaypoint> pts,
    List<double> segLens,
    double dist,
  ) {
    double acc = 0.0;
    for (int i = 0; i < segLens.length; i++) {
      final len = segLens[i];
      if (dist <= acc + len || i == segLens.length - 1) {
        final t = len > 1e-6 ? ((dist - acc) / len).clamp(0.0, 1.0) : 0.0;
        return (
          pts[i].xM + (pts[i + 1].xM - pts[i].xM) * t,
          pts[i].yM + (pts[i + 1].yM - pts[i].yM) * t,
        );
      }
      acc += len;
    }
    return (pts.last.xM, pts.last.yM);
  }
}
