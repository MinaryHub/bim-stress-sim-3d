import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'fem_solver.dart';
import 'object_placement_analyzer.dart';
import 'plain_language_explainer.dart';

/// Construction era mapped to Korean structural design codes (Legacy / KBC / KDS 41).
enum BuildingEra {
  pre2005(
    'Before 2005 (Legacy Code)',
    '2004년 이전 (구 건축법)',
    'CONC-C24',
    0.012,
  ),
  kbc2005To2015(
    '2005–2015 (KBC 2005/2009)',
    '2005~2015년 (KBC 기준)',
    'CONC-C27',
    0.015,
  ),
  kds2016Plus(
    '2016–Present (KDS 41 Modern)',
    '2016년 이후 (KDS 41 최신 내진)',
    'CONC-C30',
    0.017,
  );

  final String _en;
  final String _ko;
  final String defaultConcreteCode;
  final double typicalRebarRatio;

  String get label => tr(_en, _ko);
  const BuildingEra(
    this._en,
    this._ko,
    this.defaultConcreteCode,
    this.typicalRebarRatio,
  );
}

/// Non-expert friendly building usage categories.
enum SimpleBuildingUse {
  retailClinic(
    'Retail / Clinic / Commercial',
    '근린상가 · 병의원',
    OccupancyType.retail,
    StructuralSystem.rc,
  ),
  office(
    'Office Building',
    '일반 오피스 빌딩',
    OccupancyType.office,
    StructuralSystem.rc,
  ),
  apartment(
    'Apartment / Residential',
    '아파트 · 주거시설',
    OccupancyType.residential,
    StructuralSystem.rc,
  ),
  knowledgeFactory(
    'Knowledge Center / Factory',
    '지식산업센터 · 제조공장',
    OccupancyType.mechanical,
    StructuralSystem.src,
  ),
  warehouse(
    'Logistics / Warehouse',
    '물류창고 · 대형보관',
    OccupancyType.storage,
    StructuralSystem.steel,
  );

  final String _en;
  final String _ko;
  final OccupancyType occupancy;
  final StructuralSystem typicalSystem;

  String get label => tr(_en, _ko);
  const SimpleBuildingUse(
    this._en,
    this._ko,
    this.occupancy,
    this.typicalSystem,
  );
}

/// Approximate single-floor area tier (so beginners don't need exact column grid CAD plans).
enum FloorAreaTier {
  small('Small (~330 m² / 100 py)', '소형 (~100평 / 330m²)', 3, 2, 6.4, 6.0),
  medium('Medium (~660 m² / 200 py)', '중형 (~200평 / 660m²)', 4, 3, 7.5, 7.2),
  large('Large (~1,150 m² / 350 py)', '대형 (~350평 / 1,150m²)', 5, 3, 8.6, 8.2);

  final String _en;
  final String _ko;
  final int baysX;
  final int baysY;
  final double spanXM;
  final double spanYM;

  String get label => tr(_en, _ko);
  const FloorAreaTier(
    this._en,
    this._ko,
    this.baysX,
    this.baysY,
    this.spanXM,
    this.spanYM,
  );
}

/// Multi-equipment real-world array scenario kind.
enum EquipmentArrayPreset {
  serverRackRow4('4× AI Server Racks (Row)', 'AI 서버랙 4대 연속 배열'),
  forkliftWithPallets('Forklift (1.35× Impact) + 2 Pallets', '지게차(충격 1.35×) + 팔레트 2열'),
  rooftopChillerPair('2× Heavy Chillers (1.25× Vib.)', '대형 냉동기 2대 병렬(진동 1.25×)');

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  const EquipmentArrayPreset(this._en, this._ko);
}

/// Uncertainty safety range comparing Expected Standard Specs vs Conservative Lower-Bound Specs
/// when exact structural drawings are unavailable.
class UncertaintySafetyBand {
  final int standardScore;
  final int conservativeScore;
  final double standardMaxRatio;
  final double conservativeMaxRatio;
  final BuildingConfig conservativeConfig;
  final String summaryText;

  const UncertaintySafetyBand({
    required this.standardScore,
    required this.conservativeScore,
    required this.standardMaxRatio,
    required this.conservativeMaxRatio,
    required this.conservativeConfig,
    required this.summaryText,
  });

  bool get isEvenConservativeSafe => conservativeMaxRatio <= 1.0;
}

/// Tributary 3D load transfer distribution from a placed object to its 4 surrounding floor beams
/// and 4 corner columns (used for 3D Animated Load-Path visualization & beginner explanation).
class ObjectLoadPathTransfer {
  final PlacedObjectSpec object;
  final int bayX;
  final int bayY;
  final double x0;
  final double x1;
  final double y0;
  final double y1;
  final double floorZ;
  final double lowerFloorZ;
  // Share fractions (0..1, sum = 1.0) to the 4 bordering beams: [bottom(y0), top(y1), left(x0), right(x1)]
  final double shareBeamY0;
  final double shareBeamY1;
  final double shareBeamX0;
  final double shareBeamX1;
  // Share fractions (0..1, sum = 1.0) reaching the 4 corner columns: [(x0,y0), (x1,y0), (x1,y1), (x0,y1)]
  final List<double> cornerColumnShares;

  const ObjectLoadPathTransfer({
    required this.object,
    required this.bayX,
    required this.bayY,
    required this.x0,
    required this.x1,
    required this.y0,
    required this.y1,
    required this.floorZ,
    required this.lowerFloorZ,
    required this.shareBeamY0,
    required this.shareBeamY1,
    required this.shareBeamX0,
    required this.shareBeamX1,
    required this.cornerColumnShares,
  });
}

/// Infers realistic Korean KBC/KDS structural BIM parameters from simple non-expert inputs
/// (Construction Era + Building Use + Stories + Approximate Floor Area) and quantifies uncertainty.
class SmartBuildingEstimator {
  SmartBuildingEstimator._();

  static BuildingConfig estimateBuilding({
    required BuildingEra era,
    required SimpleBuildingUse use,
    required FloorAreaTier areaTier,
    required int stories,
    List<PlacedObjectSpec> preserveObjects = const [],
  }) {
    final st = stories.clamp(1, 8);
    final sys = use.typicalSystem;
    final isSteel = sys == StructuralSystem.steel;

    final MaterialSpec material;
    if (isSteel) {
      material = MaterialSpec.byCode(
        era == BuildingEra.pre2005 ? 'SS275' : 'SM355',
      );
    } else if (use == SimpleBuildingUse.knowledgeFactory) {
      material = MaterialSpec.byCode(
        era == BuildingEra.pre2005 ? 'CONC-C27' : 'CONC-C30',
      );
    } else {
      material = MaterialSpec.byCode(era.defaultConcreteCode);
    }

    // Select realistic column & girder sections calibrated to stories, era, and occupancy load
    final SectionSpec colSec;
    final SectionSpec beamXSec;
    final SectionSpec beamYSec;
    double slabMm;

    if (isSteel) {
      colSec = SectionSpec.columnByCode(
        st >= 4 || areaTier == FloorAreaTier.large
            ? 'H-400x400x13x21'
            : 'H-350x350x12x19',
      );
      beamXSec = SectionSpec.beamByCode(
        areaTier == FloorAreaTier.large
            ? 'H-600x200x11x17'
            : 'H-500x200x10x16',
      );
      beamYSec = SectionSpec.beamByCode('H-400x200x8x13');
      slabMm = era == BuildingEra.pre2005 ? 160 : 180;
    } else {
      final heavyUse = use == SimpleBuildingUse.knowledgeFactory ||
          use == SimpleBuildingUse.retailClinic;
      final colCode = (st >= 6 || (heavyUse && st >= 4))
          ? 'C-700x700'
          : (st >= 4 || heavyUse || era == BuildingEra.kds2016Plus)
              ? 'C-600x600'
              : (era == BuildingEra.pre2005 ? 'C-450x450' : 'C-500x500');
      final bxCode = (areaTier == FloorAreaTier.large || heavyUse)
          ? 'G-450x750'
          : (era == BuildingEra.pre2005 ? 'G-350x550' : 'G-400x650');
      final byCode = heavyUse
          ? 'G-400x650'
          : (era == BuildingEra.pre2005 ? 'G-350x550' : 'G-400x600');

      colSec = SectionSpec.columnByCode(colCode);
      beamXSec = SectionSpec.beamByCode(bxCode);
      beamYSec = SectionSpec.beamByCode(byCode);
      slabMm = heavyUse
          ? (era == BuildingEra.pre2005 ? 190 : 220)
          : (era == BuildingEra.pre2005
              ? 160
              : (era == BuildingEra.kbc2005To2015 ? 190 : 210));
    }

    final storyH = use == SimpleBuildingUse.warehouse ||
            use == SimpleBuildingUse.knowledgeFactory
        ? 4.5
        : (use == SimpleBuildingUse.apartment ? 3.0 : 3.8);
    final heights = List<double>.generate(
      st,
      (i) => i == 0 ? storyH + 0.4 : storyH,
    );
    final spansX = List<double>.filled(areaTier.baysX, areaTier.spanXM);
    final spansY = List<double>.filled(areaTier.baysY, areaTier.spanYM);

    // Modern >=4F RC/SRC buildings include an elevator core shear wall
    final walls = (!isSteel && st >= 4 && era != BuildingEra.pre2005)
        ? [
            ShearWallSpec(
              id: 'SW-CORE',
              label: tr('Core Shear Wall', '코어 전단벽'),
              axis: WallAxis.alongX,
              gridLineIndex: 1,
              bayIndex: 0,
              fromFloor: 1,
              toFloor: st,
              thicknessMm: era == BuildingEra.kds2016Plus ? 250 : 220,
            ),
          ]
        : const <ShearWallSpec>[];

    final name = tr(
      'Estimated ${st}F ${use.label} (${era.label.split(" ").first})',
      '추정 $st층 ${use.label} (${era.label.split(" ").first})',
    );

    final base = BuildingConfig(
      name: name,
      system: sys,
      spansX: spansX,
      spansY: spansY,
      storyHeights: heights,
      slabThicknessMm: slabMm,
      material: material,
      columnSection: colSec,
      beamXSection: beamXSec,
      beamYSection: beamYSec,
      supportType: SupportType.fixed,
      occupancy: use.occupancy,
      sdlKNm2: use == SimpleBuildingUse.knowledgeFactory ? 2.2 : 1.5,
      liveLoadKNm2: use.occupancy.defaultLiveLoadKNm2,
      includeSelfWeight: true,
      rcRebarRatio: era.typicalRebarRatio,
      loadCombination: LoadCombinationType.ulsGravity,
      shearWalls: walls,
      lateralConfig: LateralLoadConfig(
        useCrackedRcStiffness: era == BuildingEra.pre2005,
        enableTBeamFlange: !isSteel && era == BuildingEra.kds2016Plus,
      ),
    );

    if (preserveObjects.isEmpty) return base;
    return base.copyWith(placedObjects: preserveObjects);
  }

  /// Evaluates Conservative Lower-Bound vs Standard Expected structural safety band
  /// to protect non-experts from hidden aging/as-built discrepancies when drawings are missing.
  static UncertaintySafetyBand evaluateUncertaintyBand(
    BuildingConfig standardConfig,
    SimulationResult standardResult,
    PlainLanguageReport standardPlain,
  ) {
    final isSteel = standardConfig.material.isSteel;
    final colCat = SectionSpec.columnCatalog
        .where((s) =>
            isSteel ? s.shape == SectionShape.hBeam : s.shape == SectionShape.rect)
        .toList()
      ..sort((a, b) => a.iyM4.compareTo(b.iyM4));
    final beamCat = SectionSpec.beamCatalog
        .where((s) =>
            isSteel ? s.shape == SectionShape.hBeam : s.shape == SectionShape.rect)
        .toList()
      ..sort((a, b) => a.iyM4.compareTo(b.iyM4));

    int stepDown(List<SectionSpec> cat, String code) {
      final idx = cat.indexWhere((s) => s.code == code);
      if (idx <= 0) return 0;
      return idx - 1;
    }

    final consCol = colCat[stepDown(colCat, standardConfig.columnSection.code)];
    final consBx = beamCat[stepDown(beamCat, standardConfig.beamXSection.code)];
    final consBy = beamCat[stepDown(beamCat, standardConfig.beamYSection.code)];
    final consMat = isSteel
        ? MaterialSpec.byCode('SS275')
        : MaterialSpec.byCode('CONC-C24');

    final conservativeCfg = standardConfig.copyWith(
      material: consMat,
      columnSection: consCol,
      beamXSection: consBx,
      beamYSection: consBy,
      slabThicknessMm: math.max(140.0, standardConfig.slabThicknessMm - 20.0),
      rcRebarRatio: math.max(0.010, standardConfig.rcRebarRatio - 0.003),
      lateralConfig: standardConfig.lateralConfig.copyWith(
        useCrackedRcStiffness: !isSteel,
        enableTBeamFlange: false,
      ),
    );

    final consRes = StructuralFemSolver.solve(conservativeCfg);
    final consAssess = ObjectPlacementAnalyzer.evaluateAll(
      config: conservativeCfg,
      currentResult: consRes,
    );
    final consPlain = PlainLanguageExplainer.explain(
      result: consRes,
      objectAssessments: consAssess,
    );

    final consWorst = consAssess.isNotEmpty
        ? consAssess
            .map((a) => a.governingRatio)
            .reduce((a, b) => a >= b ? a : b)
        : consRes.maxCodeRatio;
    final stdWorst = standardConfig.placedObjects.isNotEmpty
        ? math.max(
            standardResult.maxCodeRatio,
            ObjectPlacementAnalyzer.evaluateAll(
              config: standardConfig,
              currentResult: standardResult,
            ).fold(0.0, (m, a) => math.max(m, a.governingRatio)),
          )
        : standardResult.maxCodeRatio;

    final consMaxR = math.max(consRes.maxCodeRatio, consWorst);

    final String summary;
    if (consMaxR <= 0.85) {
      summary = tr(
        'High Confidence SAFE: Even under conservative -15% aging/as-built assumptions, safety score remains ${consPlain.safetyScore}/100 (ratio ${(consMaxR * 100).toStringAsFixed(0)}%).',
        '높은 신뢰도 안전: 도면 미확인을 감안한 보수적 하한(-15% 노후·단면 축소) 가정에서도 안전점수 ${consPlain.safetyScore}점(검토비 ${(consMaxR * 100).toStringAsFixed(0)}%)으로 안전합니다.',
      );
    } else if (consMaxR <= 1.00) {
      summary = tr(
        'Borderline under Conservative Bound: Standard estimate is ${standardPlain.safetyScore} pts, but drops to ${consPlain.safetyScore} pts (${(consMaxR * 100).toStringAsFixed(0)}%) if actual sections are smaller. Place near columns.',
        '보수적 기준 주의: 표준 추정치는 ${standardPlain.safetyScore}점이나, 실제 보·슬래브가 작을 경우 ${consPlain.safetyScore}점(${(consMaxR * 100).toStringAsFixed(0)}%)까지 상승합니다. 기둥 인접 배치를 권장합니다.',
      );
    } else {
      summary = tr(
        'Blueprint Verification Needed: Conservative lower-bound exceeds 100% (${(consMaxR * 100).toStringAsFixed(0)}%). Apply a spreader plate / column-side move or send the .zip package to a structural engineer.',
        '구조도면 확인 권장: 보수적 하한 가정 시 한계의 ${(consMaxR * 100).toStringAsFixed(0)}%에 도달합니다. 하중분산판·기둥 인접 이동을 적용하거나 [구조기술사 검토 패키지]로 확인받으세요.',
      );
    }

    return UncertaintySafetyBand(
      standardScore: standardPlain.safetyScore,
      conservativeScore: consPlain.safetyScore,
      standardMaxRatio: stdWorst,
      conservativeMaxRatio: consMaxR,
      conservativeConfig: conservativeCfg,
      summaryText: summary,
    );
  }

  /// Generates multi-object real-world equipment arrays (e.g. 4 server racks in a row,
  /// forklift with 1.35× dynamic braking impact + pallet stacks, or twin chillers).
  static List<PlacedObjectSpec> generateEquipmentArray({
    required BuildingConfig config,
    required EquipmentArrayPreset preset,
    required int floor,
  }) {
    final f = floor.clamp(1, config.stories);
    final gx = config.gridX;
    final gy = config.gridY;
    final colY = gy.length > 1 ? gy[1] : config.totalDepthY * 0.5;
    final baseX = gx.length > 1 ? gx[1] : config.totalWidthX * 0.35;

    switch (preset) {
      case EquipmentArrayPreset.serverRackRow4:
        return List<PlacedObjectSpec>.generate(4, (i) {
          final x = (baseX - 1.8 + i * 1.25).clamp(0.8, config.totalWidthX - 0.8);
          final y = (colY + 0.55).clamp(0.8, config.totalDepthY - 0.8);
          return PlacedObjectSpec(
            id: 'ARR-RACK-${i + 1}',
            name: tr('AI Server Rack #${i + 1}', 'AI 서버랙 #${i + 1}'),
            category: tr('IT/Data Center', 'IT/전산'),
            floor: f,
            xM: double.parse(x.toStringAsFixed(2)),
            yM: double.parse(y.toStringAsFixed(2)),
            widthM: 0.8,
            depthM: 1.2,
            heightM: 2.2,
            weightKg: 1650,
            dynamicImpactFactor: 1.0,
          );
        });

      case EquipmentArrayPreset.forkliftWithPallets:
        final cx = config.totalWidthX * 0.5;
        final cy = config.totalDepthY * 0.5;
        return [
          PlacedObjectSpec(
            id: 'ARR-FORK-1',
            name: tr('2.5t Forklift (Moving)', '2.5톤 전동 지게차(주행충격)'),
            category: tr('Logistics/Mobile', '물류/이동'),
            floor: f,
            xM: double.parse((cx - 1.4).clamp(1.0, config.totalWidthX - 1.0).toStringAsFixed(2)),
            yM: double.parse(cy.clamp(1.2, config.totalDepthY - 1.2).toStringAsFixed(2)),
            widthM: 1.2,
            depthM: 2.3,
            heightM: 2.1,
            weightKg: 4200,
            dynamicImpactFactor: 1.35, // KDS 41 12 00 mobile impact factor
          ),
          PlacedObjectSpec(
            id: 'ARR-PALLET-1',
            name: tr('Loaded Pallet Stack A', '적재 팔레트 A'),
            category: tr('Logistics/Storage', '물류/적재'),
            floor: f,
            xM: double.parse((cx + 1.2).clamp(1.0, config.totalWidthX - 1.0).toStringAsFixed(2)),
            yM: double.parse((cy - 0.9).clamp(1.0, config.totalDepthY - 1.0).toStringAsFixed(2)),
            widthM: 1.3,
            depthM: 1.3,
            heightM: 1.6,
            weightKg: 2200,
          ),
          PlacedObjectSpec(
            id: 'ARR-PALLET-2',
            name: tr('Loaded Pallet Stack B', '적재 팔레트 B'),
            category: tr('Logistics/Storage', '물류/적재'),
            floor: f,
            xM: double.parse((cx + 1.2).clamp(1.0, config.totalWidthX - 1.0).toStringAsFixed(2)),
            yM: double.parse((cy + 0.9).clamp(1.0, config.totalDepthY - 1.0).toStringAsFixed(2)),
            widthM: 1.3,
            depthM: 1.3,
            heightM: 1.6,
            weightKg: 2200,
          ),
        ];

      case EquipmentArrayPreset.rooftopChillerPair:
        final topF = config.stories;
        return List<PlacedObjectSpec>.generate(2, (i) {
          final x = (baseX + (i == 0 ? -1.8 : 1.8))
              .clamp(1.6, config.totalWidthX - 1.6);
          return PlacedObjectSpec(
            id: 'ARR-CHILL-${i + 1}',
            name: tr('Chiller Unit #${i + 1}', '대형 냉동기 #${i + 1}'),
            category: tr('HVAC/MEP', '공조/설비'),
            floor: topF,
            xM: double.parse(x.toStringAsFixed(2)),
            yM: double.parse(colY.clamp(1.2, config.totalDepthY - 1.2).toStringAsFixed(2)),
            widthM: 2.8,
            depthM: 1.6,
            heightM: 2.2,
            weightKg: 4800,
            isLiveLoad: false,
            dynamicImpactFactor: 1.25, // Rotating machinery dynamic factor
          );
        });
    }
  }

  /// Computes tributary load-path shares from each placed object to its 4 enclosing floor beams
  /// and 4 corner columns (powering 3D Animated Load-Path visualization).
  static List<ObjectLoadPathTransfer> computeLoadPathTransfers(
    BuildingConfig config,
  ) {
    if (config.placedObjects.isEmpty) return const [];
    final gx = config.gridX;
    final gy = config.gridY;
    final gz = config.gridZ;
    final out = <ObjectLoadPathTransfer>[];

    for (final obj in config.placedObjects) {
      final floor = obj.floor.clamp(1, config.stories);
      int bx = 0;
      for (int i = 0; i < gx.length - 1; i++) {
        if (obj.xM <= gx[i + 1] + 1e-6) {
          bx = i;
          break;
        }
        bx = i;
      }
      int by = 0;
      for (int j = 0; j < gy.length - 1; j++) {
        if (obj.yM <= gy[j + 1] + 1e-6) {
          by = j;
          break;
        }
        by = j;
      }

      final x0 = gx[bx];
      final x1 = gx[bx + 1];
      final y0 = gy[by];
      final y1 = gy[by + 1];
      final lx = math.max(x1 - x0, 0.5);
      final ly = math.max(y1 - y0, 0.5);

      // Normalized local coordinates u, v in [0, 1] inside bay
      final u = ((obj.xM - x0) / lx).clamp(0.0, 1.0);
      final v = ((obj.yM - y0) / ly).clamp(0.0, 1.0);

      // Two-way slab stiffness aspect weighting (shorter span carries higher flexural share L^-3)
      final kx = 1.0 / math.pow(lx, 2);
      final ky = 1.0 / math.pow(ly, 2);
      final fracAlongX = kx / (kx + ky); // carried to Left(x0)/Right(x1) Y-beams
      final fracAlongY = ky / (kx + ky); // carried to Bottom(y0)/Top(y1) X-beams

      final shareX0 = fracAlongX * (1.0 - u);
      final shareX1 = fracAlongX * u;
      final shareY0 = fracAlongY * (1.0 - v);
      final shareY1 = fracAlongY * v;

      // Bilinear corner column reaction shares (exact static equilibrium of point load on rectangular bay!)
      final c00 = (1.0 - u) * (1.0 - v); // (x0, y0)
      final c10 = u * (1.0 - v); // (x1, y0)
      final c11 = u * v; // (x1, y1)
      final c01 = (1.0 - u) * v; // (x0, y1)

      out.add(
        ObjectLoadPathTransfer(
          object: obj,
          bayX: bx,
          bayY: by,
          x0: x0,
          x1: x1,
          y0: y0,
          y1: y1,
          floorZ: gz[floor],
          lowerFloorZ: gz[floor - 1],
          shareBeamY0: shareY0,
          shareBeamY1: shareY1,
          shareBeamX0: shareX0,
          shareBeamX1: shareX1,
          cornerColumnShares: [c00, c10, c11, c01],
        ),
      );
    }

    return out;
  }
}
