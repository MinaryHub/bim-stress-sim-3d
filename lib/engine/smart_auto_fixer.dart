import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'fem_solver.dart';
import 'object_placement_analyzer.dart';
import 'plain_language_explainer.dart';

/// 2D floor grid showing exactly where a target heavy object can be placed safely
/// (Green < 80%, Amber 80~100%, Red > 100%) plus allowable payload in kg at every cell.
class FloorSafeZoneMap {
  final int floor;
  final int nx;
  final int ny;
  final double totalWidthX;
  final double totalDepthY;
  final double objectWeightKg;
  final double objectWidthM;
  final double objectDepthM;
  final List<List<double>> ratioGrid; // [iy][ix] governing ratio
  final List<List<double>> allowableKgGrid; // [iy][ix] max safe weight (kg)
  final double bestSafeX;
  final double bestSafeY;
  final double bestSafeRatio;
  final double safeAreaPercent;
  final double cautionAreaPercent;

  const FloorSafeZoneMap({
    required this.floor,
    required this.nx,
    required this.ny,
    required this.totalWidthX,
    required this.totalDepthY,
    required this.objectWeightKg,
    required this.objectWidthM,
    required this.objectDepthM,
    required this.ratioGrid,
    required this.allowableKgGrid,
    required this.bestSafeX,
    required this.bestSafeY,
    required this.bestSafeRatio,
    required this.safeAreaPercent,
    required this.cautionAreaPercent,
  });
}

enum AutoFixKind { moveToSafeSpot, spreaderPlate, upgradeStructure }

/// A concrete, pre-verified 1-click fix proposal showing Before -> After safety impact.
class AutoFixProposal {
  final AutoFixKind kind;
  final String title;
  final String subtitle;
  final double beforeRatio;
  final double afterRatio;
  final int beforeScore;
  final int afterScore;
  final BuildingConfig patchedConfig;
  final String impactSummary;

  const AutoFixProposal({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.beforeRatio,
    required this.afterRatio,
    required this.beforeScore,
    required this.afterScore,
    required this.patchedConfig,
    required this.impactSummary,
  });

  bool get improvesSafety => afterRatio < beforeRatio - 0.005 || afterScore > beforeScore;
}

/// Result of the KDS 41 Auto-Design / VE Section Optimizer.
class VeOptimizationResult {
  final BuildingConfig optimizedConfig;
  final SimulationResult optimizedResult;
  final double beforeMaxRatio;
  final double afterMaxRatio;
  final double beforeConcreteM3;
  final double afterConcreteM3;
  final double beforeSteelTon;
  final double afterSteelTon;
  final double materialDeltaPercent; // negative = VE cost savings, positive = retrofit addition
  final int iterationsEvaluated;
  final bool targetSatisfied;
  final String summary;

  const VeOptimizationResult({
    required this.optimizedConfig,
    required this.optimizedResult,
    required this.beforeMaxRatio,
    required this.afterMaxRatio,
    required this.beforeConcreteM3,
    required this.afterConcreteM3,
    required this.beforeSteelTon,
    required this.afterSteelTon,
    required this.materialDeltaPercent,
    required this.iterationsEvaluated,
    required this.targetSatisfied,
    required this.summary,
  });
}

/// Shared optimization & guidance engine powering both:
/// - Non-Expert Easy Mode: Floor Safe-Zone Heatmap & 1-Click Auto-Fixer
/// - Professional CAE Mode: KDS 41 Auto-Design & VE Section Optimizer
class SmartAutoFixer {
  SmartAutoFixer._();

  /// Computes a fast, physics-based 2D Floor Safe-Zone Heatmap for placing an object
  /// of ([weightKg], [widthM] × [depthM]) anywhere on [floor].
  static FloorSafeZoneMap computeFloorSafeZoneMap({
    required BuildingConfig config,
    required SimulationResult baseResult,
    required int floor,
    required double weightKg,
    required double widthM,
    required double depthM,
    double dynamicImpactFactor = 1.0,
    bool includeAllCombosEnvelope = false,
    Map<String, double>? envelopeMemberMaxRatios,
    int nx = 12,
    int ny = 10,
  }) {
    final f = floor.clamp(1, config.stories);
    final totalW = config.totalWidthX;
    final totalD = config.totalDepthY;
    final gx = config.gridX;
    final gy = config.gridY;

    final h = (config.slabThicknessMm / 1000.0).clamp(0.10, 0.50);
    final dEff = math.max(h - 0.035, h * 0.78);
    final fck = config.material.isSteel ? 27.0 : config.material.nominalStrengthMPa;
    final combo = config.loadCombination;
    final loadFactor = includeAllCombosEnvelope
        ? math.max(combo.liveFactor, 1.6)
        : (combo.liveFactor > 0.01 ? combo.liveFactor : 1.0);
    final effWeightKg = weightKg * dynamicImpactFactor;
    final factoredObjKN = loadFactor * (effWeightKg * 9.80665 / 1000.0);

    // KDS 41 20 00 two-way punching shear capacity around object footprint
    final b0 = 2.0 * (widthM + dEff) + 2.0 * (depthM + dEff);
    final vc = 0.75 * 0.33 * math.sqrt(fck) * b0 * dEff * 1000.0; // kN
    final basePunchRatio = factoredObjKN / math.max(vc, 1.0);

    // Pre-index baseline floor beams & slabs for fast spatial interpolation
    final floorBeams = baseResult.members
        .where((m) => m.role != MemberRole.column && m.floor == f)
        .toList();
    final floorSlabs = baseResult.slabs.where((s) => s.floor == f).toList();

    final ratioGrid = List.generate(ny, (_) => List<double>.filled(nx, 0.0));
    final allowKgGrid = List.generate(ny, (_) => List<double>.filled(nx, 0.0));

    double bestX = totalW * 0.5;
    double bestY = totalD * 0.5;
    double bestRatio = double.infinity;
    int safeCells = 0;
    int cautionCells = 0;

    for (int iy = 0; iy < ny; iy++) {
      final y = ((iy + 0.5) / ny) * totalD;
      for (int ix = 0; ix < nx; ix++) {
        final x = ((ix + 0.5) / nx) * totalW;

        // Distance to nearest structural column grid intersection
        double minColDist = double.infinity;
        for (final cx in gx) {
          for (final cy in gy) {
            final d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
            if (d < minColDist) minColDist = d;
          }
        }

        // Find enclosing bay dimensions & baseline slab stress
        double bayLx = config.spanXM;
        double bayLy = config.spanYM;
        double baseSlabRatio = 0.35;
        for (final s in floorSlabs) {
          if (x >= s.x0 - 1e-6 &&
              x <= s.x1 + 1e-6 &&
              y >= s.y0 - 1e-6 &&
              y <= s.y1 + 1e-6) {
            bayLx = (s.x1 - s.x0).abs();
            bayLy = (s.y1 - s.y0).abs();
            baseSlabRatio = s.stressRatio;
            break;
          }
        }
        final halfDiag = 0.5 * math.sqrt(bayLx * bayLx + bayLy * bayLy);
        // Normalized mid-bay proximity: 0.0 right over column, 1.0 at bay center
        final midBayFactor = (minColDist / math.max(halfDiag, 1.0)).clamp(0.0, 1.0);

        // Near columns, load goes directly to column head -> lower punching/slab bending
        final directColRelief = minColDist < 1.1
            ? 0.45 + 0.55 * (minColDist / 1.1)
            : 1.0;
        final punchRatio = basePunchRatio * directColRelief;

        // Local slab bending stress amplification near mid-bay
        final areaEff = math.max(widthM * depthM, 0.36);
        final contactKpa = factoredObjKN / areaEff;
        final designSlabKpa = math.max(
          combo.deadFactor * (config.slabSelfWeightKNm2 + config.sdlKNm2) +
              combo.liveFactor * config.liveLoadKNm2,
          5.0,
        );
        final localSlabAdd =
            (contactKpa / (designSlabKpa * 3.8)) * (0.28 + 0.72 * midBayFactor);
        final slabRatio = baseSlabRatio + localSlabAdd;

        // Supporting beam flexural amplification: sinusoidal influence (highest at mid-span)
        double nearestBeamRatio = 0.40;
        double minBeamDist = double.infinity;
        for (final b in floorBeams) {
          final n1 = baseResult.nodes[b.startNodeId];
          final n2 = baseResult.nodes[b.endNodeId];
          final mx = 0.5 * (n1.x + n2.x);
          final my = 0.5 * (n1.y + n2.y);
          final d = math.sqrt((x - mx) * (x - mx) + (y - my) * (y - my));
          if (d < minBeamDist) {
            minBeamDist = d;
            final envR = includeAllCombosEnvelope
                ? (envelopeMemberMaxRatios?[b.tag] ?? b.codeRatio)
                : b.codeRatio;
            nearestBeamRatio = math.max(b.codeRatio, envR);
          }
        }
        final beamMomentAdd = (factoredObjKN * bayLx / 8.0) /
            math.max(
              floorBeams.isNotEmpty
                  ? floorBeams.first.codeCheck.momentCapacityKNm
                  : 350.0,
              80.0,
            ) *
            (0.20 + 0.80 * midBayFactor);
        final beamRatio = nearestBeamRatio + beamMomentAdd;

        final governing = math.max(punchRatio, math.max(slabRatio, beamRatio));
        ratioGrid[iy][ix] = governing;

        // Invert governing ratio to allowable max weight (kg) at this cell
        final allowKg = governing > 1e-4
            ? (weightKg / governing).clamp(200.0, 45000.0)
            : 45000.0;
        allowKgGrid[iy][ix] = allowKg;

        if (governing <= 0.80) {
          safeCells++;
        } else if (governing <= 1.00) {
          cautionCells++;
        }

        // Keep candidate inside valid object footprint clearance
        final halfW = widthM * 0.5;
        final halfD = depthM * 0.5;
        final fitsInside =
            x >= halfW && x <= totalW - halfW && y >= halfD && y <= totalD - halfD;
        if ((fitsInside || bestRatio == double.infinity) && governing < bestRatio) {
          bestRatio = governing;
          bestX = x.clamp(halfW.clamp(0.0, totalW * 0.5),
              math.max(halfW.clamp(0.0, totalW * 0.5), totalW - halfW));
          bestY = y.clamp(halfD.clamp(0.0, totalD * 0.5),
              math.max(halfD.clamp(0.0, totalD * 0.5), totalD - halfD));
        }
      }
    }

    final totalCells = nx * ny;
    return FloorSafeZoneMap(
      floor: f,
      nx: nx,
      ny: ny,
      totalWidthX: totalW,
      totalDepthY: totalD,
      objectWeightKg: weightKg,
      objectWidthM: widthM,
      objectDepthM: depthM,
      ratioGrid: ratioGrid,
      allowableKgGrid: allowKgGrid,
      bestSafeX: double.parse(bestX.toStringAsFixed(2)),
      bestSafeY: double.parse(bestY.toStringAsFixed(2)),
      bestSafeRatio: bestRatio.isFinite ? bestRatio : 0.0,
      safeAreaPercent: (safeCells / totalCells) * 100.0,
      cautionAreaPercent: (cautionCells / totalCells) * 100.0,
    );
  }

  /// Generates up to 3 concrete, pre-simulated 1-click Auto-Fix proposals for Easy Mode.
  static List<AutoFixProposal> generateEasyFixes({
    required BuildingConfig config,
    required SimulationResult currentResult,
    required List<ObjectThresholdAssessment> assessments,
    required PlainLanguageReport currentPlainReport,
    FloorSafeZoneMap? safeZoneMap,
  }) {
    final proposals = <AutoFixProposal>[];
    final beforeScore = currentPlainReport.safetyScore;
    final worstAssessment = assessments.isNotEmpty
        ? assessments.reduce((a, b) => a.governingRatio >= b.governingRatio ? a : b)
        : null;
    final beforeRatio = worstAssessment != null
        ? math.max(currentResult.maxCodeRatio, worstAssessment.governingRatio)
        : currentResult.maxCodeRatio;

    // 1. Move heaviest/most critical object to the safest column-adjacent green zone
    if (worstAssessment != null) {
      final obj = worstAssessment.object;
      final map = safeZoneMap ??
          computeFloorSafeZoneMap(
            config: config,
            baseResult: currentResult,
            floor: obj.floor,
            weightKg: obj.weightKg,
            widthM: obj.widthM,
            depthM: obj.depthM,
          );
      final movedObj = obj.copyWith(xM: map.bestSafeX, yM: map.bestSafeY);
      final movedCfg = config.copyWith(
        placedObjects: config.placedObjects
            .map((o) => o.id == obj.id ? movedObj : o)
            .toList(),
      );
      final movedRes = StructuralFemSolver.solve(movedCfg);
      final movedAssess = ObjectPlacementAnalyzer.evaluateAll(
        config: movedCfg,
        currentResult: movedRes,
      );
      final movedPlain = PlainLanguageExplainer.explain(
        result: movedRes,
        objectAssessments: movedAssess,
      );
      final movedWorst = movedAssess.isNotEmpty
          ? movedAssess
              .reduce((a, b) => a.governingRatio >= b.governingRatio ? a : b)
              .governingRatio
          : movedRes.maxCodeRatio;
      final afterRatio = math.max(movedRes.maxCodeRatio, movedWorst);

      proposals.add(
        AutoFixProposal(
          kind: AutoFixKind.moveToSafeSpot,
          title: tr('Auto-Move to Safest Green Zone', '안전 구역(기둥 인접)으로 자동 이동'),
          subtitle: tr(
            'Relocate "${obj.name}" to (${map.bestSafeX.toStringAsFixed(1)}m, ${map.bestSafeY.toStringAsFixed(1)}m) near column support',
            '"${obj.name}" 위치를 기둥 인접 안전 좌표 (${map.bestSafeX.toStringAsFixed(1)}m, ${map.bestSafeY.toStringAsFixed(1)}m)로 이동',
          ),
          beforeRatio: beforeRatio,
          afterRatio: afterRatio,
          beforeScore: beforeScore,
          afterScore: movedPlain.safetyScore,
          patchedConfig: movedCfg,
          impactSummary: tr(
            'Zero construction cost • Ratio ${(beforeRatio * 100).toStringAsFixed(0)}% → ${(afterRatio * 100).toStringAsFixed(0)}%',
            '보강 공사비 0원 • 위험도 ${(beforeRatio * 100).toStringAsFixed(0)}% → ${(afterRatio * 100).toStringAsFixed(0)}%',
          ),
        ),
      );

      // 2. Auto-sized steel spreader plate beneath the critical object
      double bestExtra = 0.6;
      BuildingConfig? plateCfg;
      double plateAfterRatio = beforeRatio;
      int plateAfterScore = beforeScore;

      for (final extra in const [0.4, 0.8, 1.2, 1.6]) {
        final wNew = (obj.widthM + extra).clamp(obj.widthM, config.totalWidthX * 0.7);
        final dNew = (obj.depthM + extra).clamp(obj.depthM, config.totalDepthY * 0.7);
        final spreadObj = obj.copyWith(widthM: wNew, depthM: dNew);
        final candCfg = config.copyWith(
          placedObjects: config.placedObjects
              .map((o) => o.id == obj.id ? spreadObj : o)
              .toList(),
        );
        final candRes = StructuralFemSolver.solve(candCfg);
        final candAssess = ObjectPlacementAnalyzer.evaluateAll(
          config: candCfg,
          currentResult: candRes,
        );
        final candPlain = PlainLanguageExplainer.explain(
          result: candRes,
          objectAssessments: candAssess,
        );
        final candWorst = candAssess.isNotEmpty
            ? candAssess
                .reduce((a, b) => a.governingRatio >= b.governingRatio ? a : b)
                .governingRatio
            : candRes.maxCodeRatio;
        final r = math.max(candRes.maxCodeRatio, candWorst);
        bestExtra = extra;
        plateCfg = candCfg;
        plateAfterRatio = r;
        plateAfterScore = candPlain.safetyScore;
        if (r <= 0.85) break;
      }

      if (plateCfg != null) {
        final plateThkMm = obj.weightKg > 6000 ? 20 : 16;
        final wFinal = obj.widthM + bestExtra;
        final dFinal = obj.depthM + bestExtra;
        proposals.add(
          AutoFixProposal(
            kind: AutoFixKind.spreaderPlate,
            title: tr('Add Auto-Sized Steel Spreader Plate', '맞춤 강판 하중분산판 자동 적용'),
            subtitle: tr(
              'Install SS275 ${plateThkMm}mm plate (${wFinal.toStringAsFixed(1)}×${dFinal.toStringAsFixed(1)}m) under "${obj.name}"',
              '"${obj.name}" 하부에 SS275 ${plateThkMm}mm 분산판 (${wFinal.toStringAsFixed(1)}×${dFinal.toStringAsFixed(1)}m) 설치',
            ),
            beforeRatio: beforeRatio,
            afterRatio: plateAfterRatio,
            beforeScore: beforeScore,
            afterScore: plateAfterScore,
            patchedConfig: plateCfg,
            impactSummary: tr(
              'Spreads floor pressure • Ratio ${(beforeRatio * 100).toStringAsFixed(0)}% → ${(plateAfterRatio * 100).toStringAsFixed(0)}%',
              '바닥 압력 분산 • 위험도 ${(beforeRatio * 100).toStringAsFixed(0)}% → ${(plateAfterRatio * 100).toStringAsFixed(0)}%',
            ),
          ),
        );
      }
    }

    // 3. Auto-Design Structure Retrofit (minimum section + slab upgrade)
    final veOpt = optimizeSectionsVE(
      config: config,
      currentResult: currentResult,
      targetMaxRatio: 0.85,
      allowDownsize: false,
    );
    final optAssess = ObjectPlacementAnalyzer.evaluateAll(
      config: veOpt.optimizedConfig,
      currentResult: veOpt.optimizedResult,
    );
    final optPlain = PlainLanguageExplainer.explain(
      result: veOpt.optimizedResult,
      objectAssessments: optAssess,
    );
    final optWorst = optAssess.isNotEmpty
        ? optAssess
            .reduce((a, b) => a.governingRatio >= b.governingRatio ? a : b)
            .governingRatio
        : veOpt.afterMaxRatio;
    final optAfterRatio = math.max(veOpt.afterMaxRatio, optWorst);

    proposals.add(
      AutoFixProposal(
        kind: AutoFixKind.upgradeStructure,
        title: tr('Auto-Upgrade Structure to Safe Grade', '최소 단면 자동 보강 (안전 등급 달성)'),
        subtitle: tr(
          'Auto-selects KDS 41 column/beam sections & slab thickness for ≤85% ratio',
          'KDS 41 검토비 85% 이하가 되도록 기둥·보 단면 및 슬래브 두께를 자동 보강',
        ),
        beforeRatio: beforeRatio,
        afterRatio: optAfterRatio,
        beforeScore: beforeScore,
        afterScore: optPlain.safetyScore,
        patchedConfig: veOpt.optimizedConfig,
        impactSummary: veOpt.summary,
      ),
    );

    return proposals;
  }

  /// KDS 41 Auto-Design & Value Engineering (VE) Section Optimizer.
  ///
  /// When [allowDownsize] is true (Pro VE mode), searches both smaller and larger catalog sections
  /// to minimize total concrete/steel volume while strictly enforcing:
  /// - `maxCodeRatio <= targetMaxRatio` (default 0.85)
  /// - `qaQc.gate3DriftPass == true`
  /// When [allowDownsize] is false (Retrofit mode), only upgrades sections/slabs as needed.
  static VeOptimizationResult optimizeSectionsVE({
    required BuildingConfig config,
    required SimulationResult currentResult,
    double targetMaxRatio = 0.85,
    bool allowDownsize = true,
  }) {
    final isSteel = config.material.isSteel;
    final colCatalog = SectionSpec.columnCatalog
        .where((s) => isSteel ? s.shape == SectionShape.hBeam : s.shape == SectionShape.rect)
        .toList()
      ..sort((a, b) => a.iyM4.compareTo(b.iyM4));
    final beamCatalog = SectionSpec.beamCatalog
        .where((s) => isSteel ? s.shape == SectionShape.hBeam : s.shape == SectionShape.rect)
        .toList()
      ..sort((a, b) => a.iyM4.compareTo(b.iyM4));
    final matCatalog = MaterialSpec.catalog
        .where((m) => m.isSteel == isSteel)
        .toList()
      ..sort((a, b) => a.nominalStrengthMPa.compareTo(b.nominalStrengthMPa));

    int colIdx = colCatalog.indexWhere((s) => s.code == config.columnSection.code);
    int bxIdx = beamCatalog.indexWhere((s) => s.code == config.beamXSection.code);
    int byIdx = beamCatalog.indexWhere((s) => s.code == config.beamYSection.code);
    int matIdx = matCatalog.indexWhere((m) => m.code == config.material.code);
    if (colIdx < 0) colIdx = colCatalog.length ~/ 2;
    if (bxIdx < 0) bxIdx = beamCatalog.length ~/ 2;
    if (byIdx < 0) byIdx = beamCatalog.length ~/ 2;
    if (matIdx < 0) matIdx = 0;

    var bestCfg = config;
    var bestRes = currentResult;
    int iterations = 0;

    bool isPassing(SimulationResult r) =>
        r.maxCodeRatio <= targetMaxRatio && r.qaQc.gate3DriftPass;

    // Step 1: Upgrade governing role iteratively until targetMaxRatio is satisfied
    for (int step = 0; step < 12 && !isPassing(bestRes); step++) {
      final crit = bestRes.criticalMember;
      bool changed = false;

      if (crit != null && crit.role == MemberRole.column && colIdx < colCatalog.length - 1) {
        colIdx++;
        changed = true;
      } else if (crit != null && crit.role == MemberRole.beamX && bxIdx < beamCatalog.length - 1) {
        bxIdx++;
        changed = true;
      } else if (crit != null && crit.role == MemberRole.beamY && byIdx < beamCatalog.length - 1) {
        byIdx++;
        changed = true;
      } else {
        // Fallback: bump both beams, columns, or material grade
        if (bxIdx < beamCatalog.length - 1) {
          bxIdx++;
          changed = true;
        }
        if (byIdx < beamCatalog.length - 1) {
          byIdx++;
          changed = true;
        }
        if (!changed && colIdx < colCatalog.length - 1) {
          colIdx++;
          changed = true;
        }
        if (!changed && matIdx < matCatalog.length - 1) {
          matIdx++;
          changed = true;
        }
      }

      if (!changed) break;
      final nextSlab = bestRes.qaQc.maxPunchingShearRatio > targetMaxRatio
          ? math.min(300.0, bestCfg.slabThicknessMm + 30.0)
          : bestCfg.slabThicknessMm;

      bestCfg = bestCfg.copyWith(
        material: matCatalog[matIdx],
        columnSection: colCatalog[colIdx],
        beamXSection: beamCatalog[bxIdx],
        beamYSection: beamCatalog[byIdx],
        slabThicknessMm: nextSlab,
      );
      bestRes = StructuralFemSolver.solve(bestCfg);
      iterations++;
    }

    // Step 2: If Pro VE mode (allowDownsize) and currently safe, greedily trim excess section sizes
    if (allowDownsize && isPassing(bestRes)) {
      bool improved = true;
      while (improved && iterations < 16) {
        improved = false;
        // Try trimming beams first (highest floor cost), then columns
        for (final role in [0, 1, 2]) {
          int cTry = colIdx;
          int bxTry = bxIdx;
          int byTry = byIdx;
          if (role == 0 && bxIdx > 0) {
            bxTry--;
          } else if (role == 1 && byIdx > 0) {
            byTry--;
          } else if (role == 2 && colIdx > 0) {
            cTry--;
          } else {
            continue;
          }

          final candCfg = bestCfg.copyWith(
            columnSection: colCatalog[cTry],
            beamXSection: beamCatalog[bxTry],
            beamYSection: beamCatalog[byTry],
          );
          final candRes = StructuralFemSolver.solve(candCfg);
          iterations++;
          if (isPassing(candRes)) {
            colIdx = cTry;
            bxIdx = bxTry;
            byIdx = byTry;
            bestCfg = candCfg;
            bestRes = candRes;
            improved = true;
          }
        }
      }
    }

    final beforeVol = isSteel
        ? currentResult.takeoff.steelWeightTon
        : currentResult.takeoff.concreteVolumeM3;
    final afterVol = isSteel
        ? bestRes.takeoff.steelWeightTon
        : bestRes.takeoff.concreteVolumeM3;
    final deltaPct = beforeVol > 1e-6 ? ((afterVol - beforeVol) / beforeVol) * 100.0 : 0.0;
    final unit = isSteel ? 't' : 'm³';
    final sign = deltaPct > 0 ? '+' : '';

    final summary = tr(
      'KDS Ratio ${(currentResult.maxCodeRatio * 100).toStringAsFixed(0)}% → ${(bestRes.maxCodeRatio * 100).toStringAsFixed(0)}% • Material ${beforeVol.toStringAsFixed(1)} → ${afterVol.toStringAsFixed(1)}$unit ($sign${deltaPct.toStringAsFixed(1)}%)',
      'KDS 검토비 ${(currentResult.maxCodeRatio * 100).toStringAsFixed(0)}% → ${(bestRes.maxCodeRatio * 100).toStringAsFixed(0)}% • 물량 ${beforeVol.toStringAsFixed(1)} → ${afterVol.toStringAsFixed(1)}$unit ($sign${deltaPct.toStringAsFixed(1)}%)',
    );

    return VeOptimizationResult(
      optimizedConfig: bestCfg,
      optimizedResult: bestRes,
      beforeMaxRatio: currentResult.maxCodeRatio,
      afterMaxRatio: bestRes.maxCodeRatio,
      beforeConcreteM3: currentResult.takeoff.concreteVolumeM3,
      afterConcreteM3: bestRes.takeoff.concreteVolumeM3,
      beforeSteelTon: currentResult.takeoff.steelWeightTon,
      afterSteelTon: bestRes.takeoff.steelWeightTon,
      materialDeltaPercent: deltaPct,
      iterationsEvaluated: iterations,
      targetSatisfied: isPassing(bestRes),
      summary: summary,
    );
  }
}
