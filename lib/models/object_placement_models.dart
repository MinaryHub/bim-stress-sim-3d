import 'dart:math' as math;

import '../engine/app_l10n.dart';
import 'structural_models.dart';

/// Physical 3D object / heavy equipment placed on a specific building floor
/// with real weight (kg) and footprint dimensions (width × depth × height in meters).
class PlacedObjectSpec {
  final String id;
  final String name;
  final String category;
  final int floor; // 1..stories
  final double xM; // center X (m)
  final double yM; // center Y (m)
  final double widthM; // footprint X size (m)
  final double depthM; // footprint Y size (m)
  final double heightM; // 3D visual height Z (m)
  final double weightKg; // mass in kg
  final bool isLiveLoad;
  final double dynamicImpactFactor; // KDS 41 12 00: 1.0 static, 1.25 rotating, 1.35 forklift/braking
  final double loadEccentricityM; // Center-of-gravity eccentricity (m) for unbalanced moment punching

  const PlacedObjectSpec({
    required this.id,
    required this.name,
    this.category = 'Equipment',
    required this.floor,
    required this.xM,
    required this.yM,
    required this.widthM,
    required this.depthM,
    this.heightM = 1.8,
    required this.weightKg,
    this.isLiveLoad = true,
    this.dynamicImpactFactor = 1.0,
    this.loadEccentricityM = 0.0,
  });

  double get weightTon => weightKg / 1000.0;
  double get weightKN => weightKg * 9.80665 / 1000.0;
  double get effectiveWeightKg => weightKg * dynamicImpactFactor;
  double get effectiveWeightKN => weightKN * dynamicImpactFactor;
  double get footprintAreaM2 => math.max(widthM * depthM, 0.04);
  double get contactPressureKNm2 => effectiveWeightKN / footprintAreaM2;
  double get contactPressureKgfM2 => effectiveWeightKg / footprintAreaM2;

  PlacedObjectSpec copyWith({
    String? id,
    String? name,
    String? category,
    int? floor,
    double? xM,
    double? yM,
    double? widthM,
    double? depthM,
    double? heightM,
    double? weightKg,
    bool? isLiveLoad,
    double? dynamicImpactFactor,
    double? loadEccentricityM,
  }) {
    return PlacedObjectSpec(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      floor: floor ?? this.floor,
      xM: xM ?? this.xM,
      yM: yM ?? this.yM,
      widthM: widthM ?? this.widthM,
      depthM: depthM ?? this.depthM,
      heightM: heightM ?? this.heightM,
      weightKg: weightKg ?? this.weightKg,
      isLiveLoad: isLiveLoad ?? this.isLiveLoad,
      dynamicImpactFactor: dynamicImpactFactor ?? this.dynamicImpactFactor,
      loadEccentricityM: loadEccentricityM ?? this.loadEccentricityM,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'floor': floor,
        'xM': xM,
        'yM': yM,
        'widthM': widthM,
        'depthM': depthM,
        'heightM': heightM,
        'weightKg': weightKg,
        'isLiveLoad': isLiveLoad,
        'dynamicImpactFactor': dynamicImpactFactor,
        'loadEccentricityM': loadEccentricityM,
      };

  factory PlacedObjectSpec.fromJson(Map<String, dynamic> json) =>
      PlacedObjectSpec(
        id: (json['id'] as String?) ?? 'OBJ-1',
        name: (json['name'] as String?) ?? '배치 사물',
        category: (json['category'] as String?) ?? '장비/사물',
        floor: ((json['floor'] as num?) ?? 1).toInt(),
        xM: ((json['xM'] as num?) ?? 3.6).toDouble(),
        yM: ((json['yM'] as num?) ?? 3.6).toDouble(),
        widthM: ((json['widthM'] as num?) ?? 1.5).toDouble(),
        depthM: ((json['depthM'] as num?) ?? 1.2).toDouble(),
        heightM: ((json['heightM'] as num?) ?? 1.8).toDouble(),
        weightKg: ((json['weightKg'] as num?) ?? 2000.0).toDouble(),
        isLiveLoad: (json['isLiveLoad'] as bool?) ?? true,
        dynamicImpactFactor:
            ((json['dynamicImpactFactor'] as num?) ?? 1.0).toDouble(),
        loadEccentricityM:
            ((json['loadEccentricityM'] as num?) ?? 0.0).toDouble(),
      );
}

/// Real-world heavy object / equipment presets with realistic weights & footprint sizes.
class PlacedObjectPresets {
  static List<PlacedObjectSpec> get catalog => [
    PlacedObjectSpec(
      id: 'PRESET-MRI',
      name: tr('MRI Medical Scanner', 'MRI 의료장비'),
      category: tr('Medical/Precision', '의료/정밀'),
      floor: 3,
      xM: 11.0,
      yM: 7.2,
      widthM: 2.2,
      depthM: 1.8,
      heightM: 2.1,
      weightKg: 4500,
    ),
    PlacedObjectSpec(
      id: 'PRESET-RACK',
      name: tr('High-Density AI Rack', '고밀도 AI 서버랙'),
      category: tr('IT/Data Center', 'IT/전산'),
      floor: 3,
      xM: 11.0,
      yM: 3.6,
      widthM: 0.8,
      depthM: 1.2,
      heightM: 2.2,
      weightKg: 1800,
    ),
    PlacedObjectSpec(
      id: 'PRESET-CNC',
      name: tr('Industrial CNC/Press', '산업용 CNC/프레스'),
      category: tr('Industrial/Machinery', '산업/기계'),
      floor: 2,
      xM: 11.0,
      yM: 7.2,
      widthM: 2.5,
      depthM: 1.8,
      heightM: 2.0,
      weightKg: 8000,
    ),
    PlacedObjectSpec(
      id: 'PRESET-TANK',
      name: tr('Large Water Tank', '대형 수조/물탱크'),
      category: tr('Storage/Tank', '수조/저장'),
      floor: 5,
      xM: 11.0,
      yM: 7.2,
      widthM: 3.0,
      depthM: 2.0,
      heightM: 2.0,
      weightKg: 12000,
    ),
    PlacedObjectSpec(
      id: 'PRESET-ESS',
      name: tr('ESS Battery / Vault', 'ESS 배터리/금고'),
      category: tr('Power/Special', '전력/특수'),
      floor: 3,
      xM: 11.0,
      yM: 7.2,
      widthM: 1.2,
      depthM: 1.0,
      heightM: 1.9,
      weightKg: 3200,
    ),
    PlacedObjectSpec(
      id: 'PRESET-CHILLER',
      name: tr('Heavy Chiller / AHU', '대형 냉동기/AHU'),
      category: tr('HVAC/MEP', '공조/설비'),
      floor: 5,
      xM: 11.0,
      yM: 7.2,
      widthM: 3.2,
      depthM: 1.6,
      heightM: 2.2,
      weightKg: 6500,
      isLiveLoad: false,
    ),
    PlacedObjectSpec(
      id: 'PRESET-CT',
      name: tr('CT Medical Scanner', 'CT 의료 스캐너'),
      category: tr('Medical/Precision', '의료/정밀'),
      floor: 3,
      xM: 11.0,
      yM: 7.2,
      widthM: 2.3,
      depthM: 1.1,
      heightM: 1.9,
      weightKg: 2600,
    ),
    PlacedObjectSpec(
      id: 'PRESET-UPS',
      name: tr('UPS Battery Bank', 'UPS 배터리 뱅크'),
      category: tr('IT/Data Center', 'IT/전산'),
      floor: 3,
      xM: 10.0,
      yM: 4.0,
      widthM: 1.6,
      depthM: 1.0,
      heightM: 2.0,
      weightKg: 3800,
    ),
    PlacedObjectSpec(
      id: 'PRESET-FORKLIFT',
      name: tr('2.5t Electric Forklift', '2.5톤 전동 지게차'),
      category: tr('Logistics/Mobile', '물류/이동'),
      floor: 2,
      xM: 7.2,
      yM: 7.2,
      widthM: 1.2,
      depthM: 2.4,
      heightM: 2.1,
      weightKg: 4200,
    ),
    PlacedObjectSpec(
      id: 'PRESET-VAULT',
      name: tr('Fireproof Safe / Archive', '대형 내화금고/서고'),
      category: tr('Finance/Archive', '금융/보관'),
      floor: 2,
      xM: 11.0,
      yM: 3.6,
      widthM: 1.4,
      depthM: 1.2,
      heightM: 2.1,
      weightKg: 3500,
    ),
    PlacedObjectSpec(
      id: 'PRESET-MOLD',
      name: tr('Injection Molding Press', '대형 사출성형기'),
      category: tr('Industrial/Machinery', '산업/기계'),
      floor: 1,
      xM: 11.0,
      yM: 7.2,
      widthM: 4.0,
      depthM: 1.8,
      heightM: 2.2,
      weightKg: 9500,
    ),
    PlacedObjectSpec(
      id: 'PRESET-3DP',
      name: tr('Metal 3D Printer', '금속 3D 프린터'),
      category: tr('Industrial/Precision', '산업/정밀'),
      floor: 3,
      xM: 11.0,
      yM: 7.2,
      widthM: 1.8,
      depthM: 1.4,
      heightM: 2.1,
      weightKg: 2800,
    ),
  ];
}

/// Complete engineering threshold proximity evaluation for a placed 3D object.
class ObjectThresholdAssessment {
  final PlacedObjectSpec object;
  final int bayX;
  final int bayY;
  final double punchingShearRatio;
  final double punchingCapacityKN;
  final double factoredObjectLoadKN;
  final double slabStressRatio;
  final double slabStressBeforeRatio;
  final double designLiveLoadRatio; // contact pressure / floor design live load
  final String supportingBeamTag;
  final double supportingBeamRatioBefore;
  final double supportingBeamRatioAfter;
  final String supportingColumnTag;
  final double supportingColumnRatioBefore;
  final double supportingColumnRatioAfter;
  final double deflectionRatioAfter;
  final double governingRatio;
  final String governingFactorLabel;
  final double allowableMaxWeightKg;
  final String engineeringAdvice;

  const ObjectThresholdAssessment({
    required this.object,
    required this.bayX,
    required this.bayY,
    required this.punchingShearRatio,
    required this.punchingCapacityKN,
    required this.factoredObjectLoadKN,
    required this.slabStressRatio,
    required this.slabStressBeforeRatio,
    required this.designLiveLoadRatio,
    required this.supportingBeamTag,
    required this.supportingBeamRatioBefore,
    required this.supportingBeamRatioAfter,
    required this.supportingColumnTag,
    required this.supportingColumnRatioBefore,
    required this.supportingColumnRatioAfter,
    required this.deflectionRatioAfter,
    required this.governingRatio,
    required this.governingFactorLabel,
    required this.allowableMaxWeightKg,
    required this.engineeringAdvice,
  });

  double get proximityPercent => governingRatio * 100.0;
  double get remainingMarginPercent => (1.0 - governingRatio) * 100.0;
  double get additionalAllowableKg => allowableMaxWeightKg - object.weightKg;
  bool get isOverThreshold => governingRatio > 1.0;
  bool get isNearThreshold => governingRatio >= 0.80 && governingRatio <= 1.0;

  String get verdictLabel {
    if (governingRatio > 1.0) {
      return tr('Exceeds Threshold (Retrofit / Relocate)', '임계치 초과 (보강·이동 필수)');
    }
    if (governingRatio >= 0.95) {
      return tr('Near Limit (≥95%)', '임계치 임박 (95% 이상)');
    }
    if (governingRatio >= 0.80) {
      return tr('Caution Zone (80~95%)', '주의 구간 (80~95%)');
    }
    return tr('Safe Margin Secured', '안전 여유 확보');
  }
}

/// Blueprint drawing sheet template linked with structural general-notes & member schedules.
class BlueprintSpecTemplate {
  final String code;
  final String title;
  final String subtitle;
  final BuildingConfig config;

  const BlueprintSpecTemplate({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.config,
  });

  static List<BlueprintSpecTemplate> get templates => [
        BlueprintSpecTemplate(
          code: 'S-101',
          title: tr('Office RC Structural Plan', '업무시설 RC 구조평면도'),
          subtitle: tr(
            '5F • C27 • Slab 180mm • Live 2.5 kN/m²',
            '5F • C27 • 슬래브 180mm • 활하중 2.5 kN/m²',
          ),
          config: BuildingPresets.rcOffice5F,
        ),
        BlueprintSpecTemplate(
          code: 'S-201',
          title: tr('Industrial Factory Building Plan', '지식산업센터 공장동 도면'),
          subtitle: tr(
            '6F • C30 • Slab 250mm • Heavy 6.0 kN/m²',
            '6F • C30 • 슬래브 250mm • 중하중 6.0 kN/m²',
          ),
          config: BuildingConfig(
            name: tr('Industrial Factory (S-201)', '지식산업센터 공장동 (S-201)'),
            system: StructuralSystem.rc,
            spansX: const [8.4, 8.4, 8.4],
            spansY: const [8.0, 8.0],
            storyHeights: const [5.4, 4.5, 4.5, 4.5, 4.5, 4.5],
            slabThicknessMm: 250,
            material: MaterialSpec.byCode('CONC-C30'),
            columnSection: SectionSpec.columnByCode('C-700x700'),
            beamXSection: SectionSpec.beamByCode('G-450x750'),
            beamYSection: SectionSpec.beamByCode('G-450x750'),
            supportType: SupportType.fixed,
            occupancy: OccupancyType.storage,
            sdlKNm2: 2.2,
            liveLoadKNm2: 6.0,
            includeSelfWeight: true,
            loadCombination: LoadCombinationType.ulsGravity,
            shearWalls: const [
              ShearWallSpec(
                id: 'SW-IND',
                label: 'Core Shear Wall (X)',
                axis: WallAxis.alongX,
                gridLineIndex: 1,
                bayIndex: 1,
                fromFloor: 1,
                toFloor: 6,
                thicknessMm: 350,
              ),
            ],
          ),
        ),
        BlueprintSpecTemplate(
          code: 'S-301',
          title: tr('Retail / Commercial Remodeling Plan', '근생·상가 리모델링 도면'),
          subtitle: tr(
            '4F • C24 • Slab 150mm • Live 4.0 kN/m²',
            '4F • C24 • 슬래브 150mm • 활하중 4.0 kN/m²',
          ),
          config: BuildingConfig(
            name: tr('Commercial Remodeling (S-301)', '근생·상가 리모델링 (S-301)'),
            system: StructuralSystem.rc,
            spansX: const [6.4, 7.2, 6.4],
            spansY: const [6.6, 6.6],
            storyHeights: const [4.2, 3.6, 3.6, 3.6],
            slabThicknessMm: 150,
            material: MaterialSpec.byCode('CONC-C24'),
            columnSection: SectionSpec.columnByCode('C-500x500'),
            beamXSection: SectionSpec.beamByCode('G-400x600'),
            beamYSection: SectionSpec.beamByCode('G-350x550'),
            supportType: SupportType.fixed,
            occupancy: OccupancyType.retail,
            sdlKNm2: 2.0,
            liveLoadKNm2: 4.0,
            includeSelfWeight: true,
            loadCombination: LoadCombinationType.ulsGravity,
          ),
        ),
        BlueprintSpecTemplate(
          code: 'S-401',
          title: tr('Long-Span Steel Equipment & Logistics', '철골 대스팬 장비·물류동 도면'),
          subtitle: tr(
            '3F • SM355 • Slab 210mm • Mech 7.5 kN/m²',
            '3F • SM355 • 슬래브 210mm • 기계실 7.5 kN/m²',
          ),
          config: BuildingConfig(
            name: tr('Steel Equipment Hall (S-401)', '철골 장비·물류동 (S-401)'),
            system: StructuralSystem.steel,
            spansX: const [9.0, 9.0, 9.0],
            spansY: const [8.0, 8.0],
            storyHeights: const [5.2, 4.8, 4.8],
            slabThicknessMm: 210,
            material: MaterialSpec.byCode('SM355'),
            columnSection: SectionSpec.columnByCode('H-400x400x13x21'),
            beamXSection: SectionSpec.beamByCode('H-600x200x11x17'),
            beamYSection: SectionSpec.beamByCode('H-500x200x10x16'),
            supportType: SupportType.fixed,
            occupancy: OccupancyType.mechanical,
            sdlKNm2: 1.8,
            liveLoadKNm2: 7.5,
            includeSelfWeight: true,
            loadCombination: LoadCombinationType.ulsGravity,
          ),
        ),
      ];
}
