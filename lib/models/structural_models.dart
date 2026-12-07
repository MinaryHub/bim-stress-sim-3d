import 'dart:math' as math;

import '../engine/app_l10n.dart';
import 'object_placement_models.dart';
import 'phase3_models.dart';
export 'object_placement_models.dart';
export 'phase3_models.dart';
export 'phase4_models.dart';

/// Structural system type aligned with KDS 41.
enum StructuralSystem {
  rc('RC (Reinforced Concrete)', 'RC (철근콘크리트조)'),
  steel('Steel (Structural Steel)', 'Steel (철골조)'),
  src('SRC (Composite Steel-RC)', 'SRC (철골철근콘크리트조)');

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  const StructuralSystem(this._en, this._ko);
}

/// Base support boundary condition.
enum SupportType {
  fixed('Fixed Support', '고정단 (Fixed)'),
  pinned('Pinned Support', '힌지단 (Pinned)');

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  const SupportType(this._en, this._ko);
}

/// KDS 41 12 00 occupancy live load presets.
enum OccupancyType {
  residential('Residential (Apartment)', '주거시설 (공동주택)', 2.0),
  office('Office Building', '업무시설 (사무실)', 2.5),
  retail('Retail / Commercial', '판매·상업시설', 4.0),
  serverRoom('Data Center / Server Room', '전산실·데이터센터', 5.0),
  storage('Light Storage / Archive', '경량 창고·서고', 6.0),
  mechanical('Mechanical / HVAC Room', '기계실·공조실', 7.5);

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  final double defaultLiveLoadKNm2;
  const OccupancyType(this._en, this._ko, this.defaultLiveLoadKNm2);
}

/// KDS 41 gravity & lateral (Seismic/Wind) load combinations.
enum LoadCombinationType {
  service(
    'LC1: 1.0D + 1.0L (Service)',
    'LC1: 1.0D + 1.0L (사용성)',
    'Serviceability, allowable stress & long-term deflection check',
    'KDS 41 사용성·허용응력·장기처짐 검토',
    1.0,
    1.0,
    false,
    false,
  ),
  ulsDead(
    'LC2: 1.4D (Dead ULS)',
    'LC2: 1.4D (고정하중 극한)',
    'Strength design governed by self-weight & finishes',
    'KDS 41 강도설계 (자중·마감 지배)',
    1.4,
    0.0,
    false,
    true,
  ),
  ulsGravity(
    'LC3: 1.2D + 1.6L (Gravity ULS)',
    'LC3: 1.2D + 1.6L (중력 극한)',
    'Standard ultimate gravity load combination',
    'KDS 41 강도설계 (표준 내부하중 극한)',
    1.2,
    1.6,
    false,
    true,
  ),
  patternLive(
    'LC4: 1.2D + 1.6L (Checkerboard)',
    'LC4: 1.2D + 1.6L (체커보드)',
    'Pattern live load arrangement for peak bending moment',
    'KDS 41 활하중 패턴 배치 (최대 휨응력)',
    1.2,
    1.6,
    true,
    true,
  ),
  ulsSeismicX(
    'LC5: 1.2D + 1.0L + 1.0Ex (Seismic X)',
    'LC5: 1.2D + 1.0L + 1.0Ex (지진 X)',
    'Equivalent lateral seismic load (X) + P-Delta',
    'KDS 41 17 00 등가정적 지진하중(X) + P-Delta',
    1.2,
    1.0,
    false,
    true,
    seismicXFactor: 1.0,
  ),
  ulsSeismicY(
    'LC6: 1.2D + 1.0L + 1.0Ey (Seismic Y)',
    'LC6: 1.2D + 1.0L + 1.0Ey (지진 Y)',
    'Equivalent lateral seismic load (Y) + P-Delta',
    'KDS 41 17 00 등가정적 지진하중(Y) + P-Delta',
    1.2,
    1.0,
    false,
    true,
    seismicYFactor: 1.0,
  ),
  ulsWindX(
    'LC7: 1.2D + 1.0L + 1.0Wx (Wind X)',
    'LC7: 1.2D + 1.0L + 1.0Wx (풍하중 X)',
    'Design wind load (X) + inter-story drift check',
    'KDS 41 12 00 설계풍하중(X) + 층간변위 검토',
    1.2,
    1.0,
    false,
    true,
    windXFactor: 1.0,
  );

  final String _labelEn;
  final String _labelKo;
  final String _descEn;
  final String _descKo;
  String get label => tr(_labelEn, _labelKo);
  String get description => tr(_descEn, _descKo);
  final double deadFactor;
  final double liveFactor;
  final bool checkerboardLive;
  final bool isUltimate;
  final double seismicXFactor;
  final double seismicYFactor;
  final double windXFactor;

  bool get hasLateralLoad =>
      seismicXFactor != 0 || seismicYFactor != 0 || windXFactor != 0;

  const LoadCombinationType(
    this._labelEn,
    this._labelKo,
    this._descEn,
    this._descKo,
    this.deadFactor,
    this.liveFactor,
    this.checkerboardLive,
    this.isUltimate, {
    this.seismicXFactor = 0.0,
    this.seismicYFactor = 0.0,
    this.windXFactor = 0.0,
  });
}

/// Metric / diagram rendered on the 3D structural viewport.
enum VisualizationMetric {
  codeCheckRatio('KDS 41 Code Ratio', 'KDS 41 설계검토비 (Code Ratio)', ''),
  stressRatio('Elastic Stress Ratio', '탄성 응력비 (Stress Ratio)', ''),
  combinedStress('Combined Stress (σ_comb)', '조합응력 (σ_comb)', 'MPa'),
  vonMises('von Mises Stress', 'von Mises 응력', 'MPa'),
  deflection('Deflection (δ_max)', '처짐 (δ_max)', 'mm'),
  bmd('Bending Moment (BMD 3D)', '휨모멘트도 (BMD 3D)', 'kN·m'),
  sfd('Shear Force (SFD 3D)', '전단력도 (SFD 3D)', 'kN');

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  final String unit;
  const VisualizationMetric(this._en, this._ko, this.unit);

  bool get isDiagramMode =>
      this == VisualizationMetric.bmd || this == VisualizationMetric.sfd;
}

/// Structural material specification (KS / KDS 41 database).
class MaterialSpec {
  final String code;
  final String nameEn;
  final String nameKo;
  String get name => tr(nameEn, nameKo);
  final bool isSteel;
  final double elasticModulusMPa; // E (MPa)
  final double poissonRatio; // nu
  final double unitWeightKNm3; // gamma (kN/m^3)
  final double nominalStrengthMPa; // f_ck for RC, f_y for Steel (MPa)

  const MaterialSpec({
    required this.code,
    required this.nameEn,
    required this.nameKo,
    required this.isSteel,
    required this.elasticModulusMPa,
    required this.poissonRatio,
    required this.unitWeightKNm3,
    required this.nominalStrengthMPa,
  });

  double get shearModulusMPa => elasticModulusMPa / (2.0 * (1.0 + poissonRatio));
  double get eKNm2 => elasticModulusMPa * 1000.0;
  double get gKNm2 => shearModulusMPa * 1000.0;

  double stressLimitMPa({required bool isUltimate}) {
    if (isSteel) {
      return isUltimate
          ? 0.90 * nominalStrengthMPa
          : 0.60 * nominalStrengthMPa;
    } else {
      return isUltimate
          ? 0.65 * nominalStrengthMPa
          : 0.45 * nominalStrengthMPa;
    }
  }

  double shearLimitMPa({required bool isUltimate}) {
    if (isSteel) {
      return isUltimate
          ? 0.54 * nominalStrengthMPa
          : 0.40 * nominalStrengthMPa;
    } else {
      final vc = 0.17 * math.sqrt(nominalStrengthMPa);
      return isUltimate ? 2.5 * vc : 1.5 * vc;
    }
  }

  static const List<MaterialSpec> catalog = [
    MaterialSpec(
      code: 'CONC-C24',
      nameEn: 'Concrete C24 (fck=24 MPa)',
      nameKo: '콘크리트 C24 (fck=24 MPa)',
      isSteel: false,
      elasticModulusMPa: 25800,
      poissonRatio: 0.20,
      unitWeightKNm3: 24.0,
      nominalStrengthMPa: 24.0,
    ),
    MaterialSpec(
      code: 'CONC-C27',
      nameEn: 'Concrete C27 (fck=27 MPa)',
      nameKo: '콘크리트 C27 (fck=27 MPa)',
      isSteel: false,
      elasticModulusMPa: 26700,
      poissonRatio: 0.20,
      unitWeightKNm3: 24.0,
      nominalStrengthMPa: 27.0,
    ),
    MaterialSpec(
      code: 'CONC-C30',
      nameEn: 'Concrete C30 (fck=30 MPa)',
      nameKo: '콘크리트 C30 (fck=30 MPa)',
      isSteel: false,
      elasticModulusMPa: 27600,
      poissonRatio: 0.20,
      unitWeightKNm3: 24.0,
      nominalStrengthMPa: 30.0,
    ),
    MaterialSpec(
      code: 'CONC-C35',
      nameEn: 'Concrete C35 (fck=35 MPa)',
      nameKo: '콘크리트 C35 (fck=35 MPa)',
      isSteel: false,
      elasticModulusMPa: 29000,
      poissonRatio: 0.20,
      unitWeightKNm3: 24.0,
      nominalStrengthMPa: 35.0,
    ),
    MaterialSpec(
      code: 'SS275',
      nameEn: 'Structural Steel SS275 (Fy=275 MPa)',
      nameKo: '구조용 강재 SS275 (Fy=275 MPa)',
      isSteel: true,
      elasticModulusMPa: 205000,
      poissonRatio: 0.30,
      unitWeightKNm3: 78.5,
      nominalStrengthMPa: 275.0,
    ),
    MaterialSpec(
      code: 'SM355',
      nameEn: 'Welded Steel SM355 (Fy=355 MPa)',
      nameKo: '용접구조용 강재 SM355 (Fy=355 MPa)',
      isSteel: true,
      elasticModulusMPa: 205000,
      poissonRatio: 0.30,
      unitWeightKNm3: 78.5,
      nominalStrengthMPa: 355.0,
    ),
    MaterialSpec(
      code: 'SM460',
      nameEn: 'High-Strength Steel SM460 (Fy=460 MPa)',
      nameKo: '고강도 강재 SM460 (Fy=460 MPa)',
      isSteel: true,
      elasticModulusMPa: 205000,
      poissonRatio: 0.30,
      unitWeightKNm3: 78.5,
      nominalStrengthMPa: 460.0,
    ),
  ];

  static MaterialSpec byCode(String code) =>
      catalog.firstWhere((m) => m.code == code, orElse: () => catalog[1]);
}

enum SectionShape { rect, hBeam }

/// Cross-section profile specification (KS standard sizes).
class SectionSpec {
  final String code;
  final String labelEn;
  final String labelKo;
  String get label => tr(labelEn, labelKo);
  final SectionShape shape;
  final double widthMm;
  final double heightMm;
  final double webThicknessMm;
  final double flangeThicknessMm;

  const SectionSpec({
    required this.code,
    required this.labelEn,
    required this.labelKo,
    required this.shape,
    required this.widthMm,
    required this.heightMm,
    this.webThicknessMm = 0,
    this.flangeThicknessMm = 0,
  });

  double get widthM => widthMm / 1000.0;
  double get heightM => heightMm / 1000.0;

  double get areaM2 {
    final b = widthM;
    final h = heightM;
    if (shape == SectionShape.rect) {
      return b * h;
    }
    final tw = webThicknessMm / 1000.0;
    final tf = flangeThicknessMm / 1000.0;
    final hw = math.max(0.0, h - 2.0 * tf);
    return 2.0 * b * tf + hw * tw;
  }

  double get iyM4 {
    final b = widthM;
    final h = heightM;
    if (shape == SectionShape.rect) {
      return b * math.pow(h, 3) / 12.0;
    }
    final tw = webThicknessMm / 1000.0;
    final tf = flangeThicknessMm / 1000.0;
    final hw = math.max(0.0, h - 2.0 * tf);
    return (b * math.pow(h, 3) - (b - tw) * math.pow(hw, 3)) / 12.0;
  }

  double get izM4 {
    final b = widthM;
    final h = heightM;
    if (shape == SectionShape.rect) {
      return h * math.pow(b, 3) / 12.0;
    }
    final tw = webThicknessMm / 1000.0;
    final tf = flangeThicknessMm / 1000.0;
    final hw = math.max(0.0, h - 2.0 * tf);
    return (2.0 * tf * math.pow(b, 3) + hw * math.pow(tw, 3)) / 12.0;
  }

  double get jM4 {
    final b = widthM;
    final h = heightM;
    if (shape == SectionShape.rect) {
      final a = math.max(b, h);
      final c = math.min(b, h);
      final beta = 1.0 / 3.0 - 0.21 * (c / a) * (1.0 - math.pow(c / a, 4) / 12.0);
      return beta * a * math.pow(c, 3);
    }
    final tw = webThicknessMm / 1000.0;
    final tf = flangeThicknessMm / 1000.0;
    final hw = math.max(0.0, h - 2.0 * tf);
    return (2.0 * b * math.pow(tf, 3) + hw * math.pow(tw, 3)) / 3.0;
  }

  double get zyM3 => iyM4 / (heightM / 2.0);
  double get zzM3 => izM4 / (widthM / 2.0);

  /// Plastic section modulus Zpx (m^3) for steel flexural design (KDS 41 30 00).
  double get zpxM3 {
    final b = widthM;
    final h = heightM;
    if (shape == SectionShape.rect) {
      return b * h * h / 4.0;
    }
    final tw = webThicknessMm / 1000.0;
    final tf = flangeThicknessMm / 1000.0;
    final hw = math.max(0.0, h - 2.0 * tf);
    return b * tf * (h - tf) + 0.25 * tw * hw * hw;
  }

  /// Radius of gyration ry (strong) and rz (weak) in meters.
  double get ryM => math.sqrt(iyM4 / math.max(areaM2, 1e-9));
  double get rzM => math.sqrt(izM4 / math.max(areaM2, 1e-9));

  double get shearAreaM2 {
    if (shape == SectionShape.rect) {
      return areaM2 * 5.0 / 6.0;
    }
    final tw = webThicknessMm / 1000.0;
    return heightM * tw;
  }

  static const List<SectionSpec> columnCatalog = [
    SectionSpec(
      code: 'C-450x450',
      labelEn: 'RC Column 450×450',
      labelKo: 'RC 기둥 450×450',
      shape: SectionShape.rect,
      widthMm: 450,
      heightMm: 450,
    ),
    SectionSpec(
      code: 'C-500x500',
      labelEn: 'RC Column 500×500',
      labelKo: 'RC 기둥 500×500',
      shape: SectionShape.rect,
      widthMm: 500,
      heightMm: 500,
    ),
    SectionSpec(
      code: 'C-600x600',
      labelEn: 'RC Column 600×600',
      labelKo: 'RC 기둥 600×600',
      shape: SectionShape.rect,
      widthMm: 600,
      heightMm: 600,
    ),
    SectionSpec(
      code: 'C-700x700',
      labelEn: 'RC Column 700×700',
      labelKo: 'RC 기둥 700×700',
      shape: SectionShape.rect,
      widthMm: 700,
      heightMm: 700,
    ),
    SectionSpec(
      code: 'C-800x800',
      labelEn: 'RC Column 800×800',
      labelKo: 'RC 기둥 800×800',
      shape: SectionShape.rect,
      widthMm: 800,
      heightMm: 800,
    ),
    SectionSpec(
      code: 'H-300x300x10x15',
      labelEn: 'H-300×300×10×15 (Steel Col)',
      labelKo: 'H-300×300×10×15 (철골기둥)',
      shape: SectionShape.hBeam,
      widthMm: 300,
      heightMm: 300,
      webThicknessMm: 10,
      flangeThicknessMm: 15,
    ),
    SectionSpec(
      code: 'H-350x350x12x19',
      labelEn: 'H-350×350×12×19 (Steel Col)',
      labelKo: 'H-350×350×12×19 (철골기둥)',
      shape: SectionShape.hBeam,
      widthMm: 350,
      heightMm: 350,
      webThicknessMm: 12,
      flangeThicknessMm: 19,
    ),
    SectionSpec(
      code: 'H-400x400x13x21',
      labelEn: 'H-400×400×13×21 (Steel Col)',
      labelKo: 'H-400×400×13×21 (철골기둥)',
      shape: SectionShape.hBeam,
      widthMm: 400,
      heightMm: 400,
      webThicknessMm: 13,
      flangeThicknessMm: 21,
    ),
    SectionSpec(
      code: 'H-428x407x20x35',
      labelEn: 'H-428×407×20×35 (Heavy Col)',
      labelKo: 'H-428×407×20×35 (중량기둥)',
      shape: SectionShape.hBeam,
      widthMm: 407,
      heightMm: 428,
      webThicknessMm: 20,
      flangeThicknessMm: 35,
    ),
  ];

  static const List<SectionSpec> beamCatalog = [
    SectionSpec(
      code: 'G-350x550',
      labelEn: 'RC Beam 350×550',
      labelKo: 'RC 보 350×550',
      shape: SectionShape.rect,
      widthMm: 350,
      heightMm: 550,
    ),
    SectionSpec(
      code: 'G-400x600',
      labelEn: 'RC Beam 400×600',
      labelKo: 'RC 보 400×600',
      shape: SectionShape.rect,
      widthMm: 400,
      heightMm: 600,
    ),
    SectionSpec(
      code: 'G-400x650',
      labelEn: 'RC Beam 400×650',
      labelKo: 'RC 보 400×650',
      shape: SectionShape.rect,
      widthMm: 400,
      heightMm: 650,
    ),
    SectionSpec(
      code: 'G-450x750',
      labelEn: 'RC Beam 450×750',
      labelKo: 'RC 보 450×750',
      shape: SectionShape.rect,
      widthMm: 450,
      heightMm: 750,
    ),
    SectionSpec(
      code: 'G-500x850',
      labelEn: 'RC Beam 500×850',
      labelKo: 'RC 보 500×850',
      shape: SectionShape.rect,
      widthMm: 500,
      heightMm: 850,
    ),
    SectionSpec(
      code: 'H-400x200x8x13',
      labelEn: 'H-400×200×8×13 (Steel Beam)',
      labelKo: 'H-400×200×8×13 (철골보)',
      shape: SectionShape.hBeam,
      widthMm: 200,
      heightMm: 400,
      webThicknessMm: 8,
      flangeThicknessMm: 13,
    ),
    SectionSpec(
      code: 'H-500x200x10x16',
      labelEn: 'H-500×200×10×16 (Steel Beam)',
      labelKo: 'H-500×200×10×16 (철골보)',
      shape: SectionShape.hBeam,
      widthMm: 200,
      heightMm: 500,
      webThicknessMm: 10,
      flangeThicknessMm: 16,
    ),
    SectionSpec(
      code: 'H-600x200x11x17',
      labelEn: 'H-600×200×11×17 (Steel Beam)',
      labelKo: 'H-600×200×11×17 (철골보)',
      shape: SectionShape.hBeam,
      widthMm: 200,
      heightMm: 600,
      webThicknessMm: 11,
      flangeThicknessMm: 17,
    ),
    SectionSpec(
      code: 'H-700x300x13x24',
      labelEn: 'H-700×300×13×24 (Long-Span Beam)',
      labelKo: 'H-700×300×13×24 (대스팬 보)',
      shape: SectionShape.hBeam,
      widthMm: 300,
      heightMm: 700,
      webThicknessMm: 13,
      flangeThicknessMm: 24,
    ),
  ];

  static List<SectionSpec> get allCatalog => [...columnCatalog, ...beamCatalog];

  static SectionSpec columnByCode(String code) =>
      columnCatalog.firstWhere((s) => s.code == code, orElse: () => columnCatalog[2]);

  static SectionSpec beamByCode(String code) =>
      beamCatalog.firstWhere((s) => s.code == code, orElse: () => beamCatalog[2]);

  static SectionSpec anyByCode(String code) =>
      allCatalog.firstWhere((s) => s.code == code, orElse: () => beamCatalog[2]);
}

/// Per-member engineering override (individual section retrofit or beam end pin release).
class MemberOverride {
  final String memberTag; // e.g., GX2-3F, C5-1F
  final String? customSectionCode;
  final bool pinnedEnds; // Beam End Release (My=0 at both ends)

  const MemberOverride({
    required this.memberTag,
    this.customSectionCode,
    this.pinnedEnds = false,
  });

  MemberOverride copyWith({
    String? customSectionCode,
    bool clearSection = false,
    bool? pinnedEnds,
  }) {
    return MemberOverride(
      memberTag: memberTag,
      customSectionCode:
          clearSection ? null : (customSectionCode ?? this.customSectionCode),
      pinnedEnds: pinnedEnds ?? this.pinnedEnds,
    );
  }

  Map<String, dynamic> toJson() => {
        'memberTag': memberTag,
        if (customSectionCode != null) 'customSectionCode': customSectionCode,
        'pinnedEnds': pinnedEnds,
      };

  factory MemberOverride.fromJson(Map<String, dynamic> json) => MemberOverride(
        memberTag: json['memberTag'] as String,
        customSectionCode: json['customSectionCode'] as String?,
        pinnedEnds: (json['pinnedEnds'] as bool?) ?? false,
      );
}

/// Internal concentrated equipment/heavy-object point load on a specific floor.
class PointLoadSpec {
  final String id;
  final String label;
  final int floor; // 1..stories
  final double xM;
  final double yM;
  final double loadKN;
  final bool isLiveLoad;

  const PointLoadSpec({
    required this.id,
    required this.label,
    required this.floor,
    required this.xM,
    required this.yM,
    required this.loadKN,
    this.isLiveLoad = true,
  });

  PointLoadSpec copyWith({
    String? id,
    String? label,
    int? floor,
    double? xM,
    double? yM,
    double? loadKN,
    bool? isLiveLoad,
  }) {
    return PointLoadSpec(
      id: id ?? this.id,
      label: label ?? this.label,
      floor: floor ?? this.floor,
      xM: xM ?? this.xM,
      yM: yM ?? this.yM,
      loadKN: loadKN ?? this.loadKN,
      isLiveLoad: isLiveLoad ?? this.isLiveLoad,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'floor': floor,
        'xM': xM,
        'yM': yM,
        'loadKN': loadKN,
        'isLiveLoad': isLiveLoad,
      };

  factory PointLoadSpec.fromJson(Map<String, dynamic> json) => PointLoadSpec(
        id: json['id'] as String,
        label: json['label'] as String,
        floor: (json['floor'] as num).toInt(),
        xM: (json['xM'] as num).toDouble(),
        yM: (json['yM'] as num).toDouble(),
        loadKN: (json['loadKN'] as num).toDouble(),
        isLiveLoad: (json['isLiveLoad'] as bool?) ?? true,
      );
}

/// Internal wall / masonry / partition line load on a specific floor.
class LineLoadSpec {
  final String id;
  final String label;
  final int floor;
  final double x1M;
  final double y1M;
  final double x2M;
  final double y2M;
  final double loadKNm; // kN/m along line
  final bool isLiveLoad;

  const LineLoadSpec({
    required this.id,
    required this.label,
    required this.floor,
    required this.x1M,
    required this.y1M,
    required this.x2M,
    required this.y2M,
    required this.loadKNm,
    this.isLiveLoad = false,
  });

  double get lengthM =>
      math.sqrt(math.pow(x2M - x1M, 2) + math.pow(y2M - y1M, 2));

  double get totalLoadKN => loadKNm * lengthM;

  LineLoadSpec copyWith({
    int? floor,
    double? x1M,
    double? y1M,
    double? x2M,
    double? y2M,
    double? loadKNm,
    bool? isLiveLoad,
  }) {
    return LineLoadSpec(
      id: id,
      label: label,
      floor: floor ?? this.floor,
      x1M: x1M ?? this.x1M,
      y1M: y1M ?? this.y1M,
      x2M: x2M ?? this.x2M,
      y2M: y2M ?? this.y2M,
      loadKNm: loadKNm ?? this.loadKNm,
      isLiveLoad: isLiveLoad ?? this.isLiveLoad,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'floor': floor,
        'x1M': x1M,
        'y1M': y1M,
        'x2M': x2M,
        'y2M': y2M,
        'loadKNm': loadKNm,
        'isLiveLoad': isLiveLoad,
      };

  factory LineLoadSpec.fromJson(Map<String, dynamic> json) => LineLoadSpec(
        id: json['id'] as String,
        label: json['label'] as String,
        floor: (json['floor'] as num).toInt(),
        x1M: (json['x1M'] as num).toDouble(),
        y1M: (json['y1M'] as num).toDouble(),
        x2M: (json['x2M'] as num).toDouble(),
        y2M: (json['y2M'] as num).toDouble(),
        loadKNm: (json['loadKNm'] as num).toDouble(),
        isLiveLoad: (json['isLiveLoad'] as bool?) ?? false,
      );
}

/// Bay-specific extra area load (e.g., mechanical room, server zone, archive storage).
class PatchLoadSpec {
  final String id;
  final String label;
  final int floor;
  final int bayX; // 0..baysX-1
  final int bayY; // 0..baysY-1
  final double extraLoadKNm2;
  final bool isLiveLoad;

  const PatchLoadSpec({
    required this.id,
    required this.label,
    required this.floor,
    required this.bayX,
    required this.bayY,
    required this.extraLoadKNm2,
    this.isLiveLoad = true,
  });

  PatchLoadSpec copyWith({
    int? floor,
    int? bayX,
    int? bayY,
    double? extraLoadKNm2,
    bool? isLiveLoad,
  }) {
    return PatchLoadSpec(
      id: id,
      label: label,
      floor: floor ?? this.floor,
      bayX: bayX ?? this.bayX,
      bayY: bayY ?? this.bayY,
      extraLoadKNm2: extraLoadKNm2 ?? this.extraLoadKNm2,
      isLiveLoad: isLiveLoad ?? this.isLiveLoad,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'floor': floor,
        'bayX': bayX,
        'bayY': bayY,
        'extraLoadKNm2': extraLoadKNm2,
        'isLiveLoad': isLiveLoad,
      };

  factory PatchLoadSpec.fromJson(Map<String, dynamic> json) => PatchLoadSpec(
        id: json['id'] as String,
        label: json['label'] as String,
        floor: (json['floor'] as num).toInt(),
        bayX: (json['bayX'] as num).toInt(),
        bayY: (json['bayY'] as num).toInt(),
        extraLoadKNm2: (json['extraLoadKNm2'] as num).toDouble(),
        isLiveLoad: (json['isLiveLoad'] as bool?) ?? true,
      );
}

/// Full editable BIM structural building configuration (supports variable bays/stories & member overrides).
class BuildingConfig {
  final String name;
  final StructuralSystem system;
  final List<double> spansX; // length = baysX
  final List<double> spansY; // length = baysY
  final List<double> storyHeights; // length = stories
  final double slabThicknessMm;
  final MaterialSpec material;
  final SectionSpec columnSection;
  final SectionSpec beamXSection;
  final SectionSpec beamYSection;
  final SupportType supportType;
  final OccupancyType occupancy;
  final double sdlKNm2;
  final double liveLoadKNm2;
  final bool includeSelfWeight;
  final LoadCombinationType loadCombination;
  final List<PointLoadSpec> pointLoads;
  final List<LineLoadSpec> lineLoads;
  final List<PatchLoadSpec> patchLoads;
  final Map<String, MemberOverride> memberOverrides;
  final double rcRebarRatio;
  final List<ShearWallSpec> shearWalls;
  final LateralLoadConfig lateralConfig;
  final List<RfiPinSpec> rfiPins;
  final List<PlacedObjectSpec> placedObjects;

  const BuildingConfig({
    required this.name,
    required this.system,
    required this.spansX,
    required this.spansY,
    required this.storyHeights,
    required this.slabThicknessMm,
    required this.material,
    required this.columnSection,
    required this.beamXSection,
    required this.beamYSection,
    required this.supportType,
    required this.occupancy,
    required this.sdlKNm2,
    required this.liveLoadKNm2,
    required this.includeSelfWeight,
    required this.loadCombination,
    this.pointLoads = const [],
    this.lineLoads = const [],
    this.patchLoads = const [],
    this.memberOverrides = const {},
    this.rcRebarRatio = 0.015,
    this.shearWalls = const [],
    this.lateralConfig = const LateralLoadConfig(),
    this.rfiPins = const [],
    this.placedObjects = const [],
  });

  int get baysX => spansX.length;
  int get baysY => spansY.length;
  int get stories => storyHeights.length;

  /// Representative average/first span getters for uniform sliders.
  double get spanXM => spansX.isEmpty ? 7.2 : spansX.first;
  double get spanYM => spansY.isEmpty ? 7.2 : spansY.first;
  double get storyHeightM => storyHeights.isEmpty ? 3.9 : storyHeights.first;

  bool get hasVariableSpans =>
      spansX.toSet().length > 1 ||
      spansY.toSet().length > 1 ||
      storyHeights.toSet().length > 1;

  List<double> get gridX {
    final out = <double>[0.0];
    double acc = 0.0;
    for (final s in spansX) {
      acc += s;
      out.add(acc);
    }
    return out;
  }

  List<double> get gridY {
    final out = <double>[0.0];
    double acc = 0.0;
    for (final s in spansY) {
      acc += s;
      out.add(acc);
    }
    return out;
  }

  List<double> get gridZ {
    final out = <double>[0.0];
    double acc = 0.0;
    for (final h in storyHeights) {
      acc += h;
      out.add(acc);
    }
    return out;
  }

  double get totalWidthX => spansX.fold(0.0, (a, b) => a + b);
  double get totalDepthY => spansY.fold(0.0, (a, b) => a + b);
  double get totalHeightZ => storyHeights.fold(0.0, (a, b) => a + b);
  double get grossFloorAreaM2 => totalWidthX * totalDepthY * stories;
  double get slabSelfWeightKNm2 => (slabThicknessMm / 1000.0) * 24.0;

  BuildingConfig copyWith({
    String? name,
    StructuralSystem? system,
    int? baysX,
    int? baysY,
    int? stories,
    double? spanXM,
    double? spanYM,
    double? storyHeightM,
    List<double>? spansX,
    List<double>? spansY,
    List<double>? storyHeights,
    double? slabThicknessMm,
    MaterialSpec? material,
    SectionSpec? columnSection,
    SectionSpec? beamXSection,
    SectionSpec? beamYSection,
    SupportType? supportType,
    OccupancyType? occupancy,
    double? sdlKNm2,
    double? liveLoadKNm2,
    bool? includeSelfWeight,
    LoadCombinationType? loadCombination,
    List<PointLoadSpec>? pointLoads,
    List<LineLoadSpec>? lineLoads,
    List<PatchLoadSpec>? patchLoads,
    Map<String, MemberOverride>? memberOverrides,
    double? rcRebarRatio,
    List<ShearWallSpec>? shearWalls,
    LateralLoadConfig? lateralConfig,
    List<RfiPinSpec>? rfiPins,
    List<PlacedObjectSpec>? placedObjects,
  }) {
    List<double> nextSpansX = spansX ?? List<double>.from(this.spansX);
    if (spanXM != null) {
      nextSpansX = List<double>.filled(baysX ?? nextSpansX.length, spanXM);
    } else if (baysX != null && baysX != nextSpansX.length) {
      final fill = nextSpansX.isNotEmpty ? nextSpansX.last : 7.2;
      nextSpansX = List<double>.generate(
        baysX,
        (i) => i < nextSpansX.length ? nextSpansX[i] : fill,
      );
    }

    List<double> nextSpansY = spansY ?? List<double>.from(this.spansY);
    if (spanYM != null) {
      nextSpansY = List<double>.filled(baysY ?? nextSpansY.length, spanYM);
    } else if (baysY != null && baysY != nextSpansY.length) {
      final fill = nextSpansY.isNotEmpty ? nextSpansY.last : 7.2;
      nextSpansY = List<double>.generate(
        baysY,
        (i) => i < nextSpansY.length ? nextSpansY[i] : fill,
      );
    }

    List<double> nextHeights =
        storyHeights ?? List<double>.from(this.storyHeights);
    if (storyHeightM != null) {
      nextHeights =
          List<double>.filled(stories ?? nextHeights.length, storyHeightM);
    } else if (stories != null && stories != nextHeights.length) {
      final fill = nextHeights.isNotEmpty ? nextHeights.last : 3.9;
      nextHeights = List<double>.generate(
        stories,
        (i) => i < nextHeights.length ? nextHeights[i] : fill,
      );
    }

    final maxX = nextSpansX.fold(0.0, (a, b) => a + b);
    final maxY = nextSpansY.fold(0.0, (a, b) => a + b);
    final nStories = nextHeights.length;
    final nBaysX = nextSpansX.length;
    final nBaysY = nextSpansY.length;

    final clampedPoints = (pointLoads ?? this.pointLoads)
        .map(
          (p) => p.copyWith(
            floor: p.floor.clamp(1, nStories),
            xM: p.xM.clamp(0.0, maxX),
            yM: p.yM.clamp(0.0, maxY),
          ),
        )
        .toList();

    final clampedLines = (lineLoads ?? this.lineLoads)
        .map(
          (l) => l.copyWith(
            floor: l.floor.clamp(1, nStories),
            x1M: l.x1M.clamp(0.0, maxX),
            y1M: l.y1M.clamp(0.0, maxY),
            x2M: l.x2M.clamp(0.0, maxX),
            y2M: l.y2M.clamp(0.0, maxY),
          ),
        )
        .toList();

    final clampedPatches = (patchLoads ?? this.patchLoads)
        .map(
          (p) => p.copyWith(
            floor: p.floor.clamp(1, nStories),
            bayX: p.bayX.clamp(0, nBaysX - 1),
            bayY: p.bayY.clamp(0, nBaysY - 1),
          ),
        )
        .toList();

    final clampedWalls = (shearWalls ?? this.shearWalls).map((w) {
      final maxLine = w.axis == WallAxis.alongX ? nBaysY : nBaysX;
      final maxBay = w.axis == WallAxis.alongX ? nBaysX - 1 : nBaysY - 1;
      final f0 = w.fromFloor.clamp(1, nStories);
      final f1 = w.toFloor.clamp(f0, nStories);
      return w.copyWith(
        gridLineIndex: w.gridLineIndex.clamp(0, maxLine),
        bayIndex: w.bayIndex.clamp(0, maxBay),
        fromFloor: f0,
        toFloor: f1,
      );
    }).toList();

    final clampedRfis = (rfiPins ?? this.rfiPins)
        .map(
          (r) => r.copyWith(
            floor: r.floor.clamp(1, nStories),
            xM: r.xM.clamp(0.0, maxX),
            yM: r.yM.clamp(0.0, maxY),
          ),
        )
        .toList();

    final clampedObjects = (placedObjects ?? this.placedObjects)
        .map(
          (o) => o.copyWith(
            floor: o.floor.clamp(1, nStories),
            xM: o.xM.clamp(0.0, maxX),
            yM: o.yM.clamp(0.0, maxY),
            widthM: o.widthM.clamp(0.2, maxX),
            depthM: o.depthM.clamp(0.2, maxY),
          ),
        )
        .toList();

    return BuildingConfig(
      name: name ?? this.name,
      system: system ?? this.system,
      spansX: nextSpansX,
      spansY: nextSpansY,
      storyHeights: nextHeights,
      slabThicknessMm: slabThicknessMm ?? this.slabThicknessMm,
      material: material ?? this.material,
      columnSection: columnSection ?? this.columnSection,
      beamXSection: beamXSection ?? this.beamXSection,
      beamYSection: beamYSection ?? this.beamYSection,
      supportType: supportType ?? this.supportType,
      occupancy: occupancy ?? this.occupancy,
      sdlKNm2: sdlKNm2 ?? this.sdlKNm2,
      liveLoadKNm2: liveLoadKNm2 ?? this.liveLoadKNm2,
      includeSelfWeight: includeSelfWeight ?? this.includeSelfWeight,
      loadCombination: loadCombination ?? this.loadCombination,
      pointLoads: clampedPoints,
      lineLoads: clampedLines,
      patchLoads: clampedPatches,
      memberOverrides: memberOverrides ?? this.memberOverrides,
      rcRebarRatio: rcRebarRatio ?? this.rcRebarRatio,
      shearWalls: clampedWalls,
      lateralConfig: lateralConfig ?? this.lateralConfig,
      rfiPins: clampedRfis,
      placedObjects: clampedObjects,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': '3.3',
        'name': name,
        'system': system.name,
        'spansX': spansX,
        'spansY': spansY,
        'storyHeights': storyHeights,
        'slabThicknessMm': slabThicknessMm,
        'materialCode': material.code,
        'columnSectionCode': columnSection.code,
        'beamXSectionCode': beamXSection.code,
        'beamYSectionCode': beamYSection.code,
        'supportType': supportType.name,
        'occupancy': occupancy.name,
        'sdlKNm2': sdlKNm2,
        'liveLoadKNm2': liveLoadKNm2,
        'includeSelfWeight': includeSelfWeight,
        'loadCombination': loadCombination.name,
        'rcRebarRatio': rcRebarRatio,
        'pointLoads': pointLoads.map((e) => e.toJson()).toList(),
        'lineLoads': lineLoads.map((e) => e.toJson()).toList(),
        'patchLoads': patchLoads.map((e) => e.toJson()).toList(),
        'memberOverrides':
            memberOverrides.values.map((e) => e.toJson()).toList(),
        'shearWalls': shearWalls.map((e) => e.toJson()).toList(),
        'lateralConfig': lateralConfig.toJson(),
        'rfiPins': rfiPins.map((e) => e.toJson()).toList(),
        'placedObjects': placedObjects.map((e) => e.toJson()).toList(),
      };

  factory BuildingConfig.fromJson(Map<String, dynamic> json) {
    final overridesList = (json['memberOverrides'] as List<dynamic>?) ?? [];
    final overridesMap = <String, MemberOverride>{};
    for (final raw in overridesList) {
      final ov = MemberOverride.fromJson(raw as Map<String, dynamic>);
      overridesMap[ov.memberTag] = ov;
    }

    return BuildingConfig(
      name: (json['name'] as String?) ?? '불러온 프로젝트',
      system: StructuralSystem.values.firstWhere(
        (e) => e.name == json['system'],
        orElse: () => StructuralSystem.rc,
      ),
      spansX: ((json['spansX'] as List<dynamic>?) ?? [7.2, 7.2])
          .map((e) => (e as num).toDouble())
          .toList(),
      spansY: ((json['spansY'] as List<dynamic>?) ?? [7.2, 7.2])
          .map((e) => (e as num).toDouble())
          .toList(),
      storyHeights: ((json['storyHeights'] as List<dynamic>?) ?? [4.2, 3.9, 3.9])
          .map((e) => (e as num).toDouble())
          .toList(),
      slabThicknessMm: ((json['slabThicknessMm'] as num?) ?? 180).toDouble(),
      material: MaterialSpec.byCode((json['materialCode'] as String?) ?? 'CONC-C27'),
      columnSection: SectionSpec.columnByCode(
        (json['columnSectionCode'] as String?) ?? 'C-600x600',
      ),
      beamXSection: SectionSpec.beamByCode(
        (json['beamXSectionCode'] as String?) ?? 'G-400x650',
      ),
      beamYSection: SectionSpec.beamByCode(
        (json['beamYSectionCode'] as String?) ?? 'G-400x650',
      ),
      supportType: SupportType.values.firstWhere(
        (e) => e.name == json['supportType'],
        orElse: () => SupportType.fixed,
      ),
      occupancy: OccupancyType.values.firstWhere(
        (e) => e.name == json['occupancy'],
        orElse: () => OccupancyType.office,
      ),
      sdlKNm2: ((json['sdlKNm2'] as num?) ?? 2.0).toDouble(),
      liveLoadKNm2: ((json['liveLoadKNm2'] as num?) ?? 2.5).toDouble(),
      includeSelfWeight: (json['includeSelfWeight'] as bool?) ?? true,
      loadCombination: LoadCombinationType.values.firstWhere(
        (e) => e.name == json['loadCombination'],
        orElse: () => LoadCombinationType.ulsGravity,
      ),
      rcRebarRatio: ((json['rcRebarRatio'] as num?) ?? 0.015).toDouble(),
      pointLoads: ((json['pointLoads'] as List<dynamic>?) ?? [])
          .map((e) => PointLoadSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
      lineLoads: ((json['lineLoads'] as List<dynamic>?) ?? [])
          .map((e) => LineLoadSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
      patchLoads: ((json['patchLoads'] as List<dynamic>?) ?? [])
          .map((e) => PatchLoadSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
      memberOverrides: overridesMap,
      shearWalls: ((json['shearWalls'] as List<dynamic>?) ?? [])
          .map((e) => ShearWallSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
      lateralConfig: json['lateralConfig'] != null
          ? LateralLoadConfig.fromJson(
              json['lateralConfig'] as Map<String, dynamic>,
            )
          : const LateralLoadConfig(),
      rfiPins: ((json['rfiPins'] as List<dynamic>?) ?? [])
          .map((e) => RfiPinSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
      placedObjects: ((json['placedObjects'] as List<dynamic>?) ?? [])
          .map((e) => PlacedObjectSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Curated Korean architectural building presets (including variable-span real-world models).
class BuildingPresets {
  static List<BuildingConfig> get all => [
        rcOffice5F,
        steelCommercial4F,
        rcApartment6F,
        steelDataCenter3F,
      ];

  static BuildingConfig get rcOffice5F => BuildingConfig(
        name: tr('Standard 5F RC Office (Core Wall)', '표준 5층 RC 업무시설 (코어벽)'),
        system: StructuralSystem.rc,
        spansX: const [6.8, 8.4, 6.8],
        spansY: const [7.2, 7.2],
        storyHeights: const [5.1, 3.9, 3.9, 3.9, 3.9], // 1F high lobby
        slabThicknessMm: 180,
        material: MaterialSpec.byCode('CONC-C27'),
        columnSection: SectionSpec.columnByCode('C-600x600'),
        beamXSection: SectionSpec.beamByCode('G-400x650'),
        beamYSection: SectionSpec.beamByCode('G-400x650'),
        supportType: SupportType.fixed,
        occupancy: OccupancyType.office,
        sdlKNm2: 2.0,
        liveLoadKNm2: 2.5,
        includeSelfWeight: true,
        loadCombination: LoadCombinationType.ulsGravity,
        pointLoads: [
          PointLoadSpec(
            id: 'PL-1',
            label: tr('3F Server Rack Point Load', '3층 서버랙 집중하중'),
            floor: 3,
            xM: 11.0,
            yM: 3.6,
            loadKN: 85.0,
            isLiveLoad: true,
          ),
          PointLoadSpec(
            id: 'PL-2',
            label: tr('Roof Cooling Tower', '옥상 냉각탑 장비'),
            floor: 5,
            xM: 11.0,
            yM: 10.8,
            loadKN: 120.0,
            isLiveLoad: false,
          ),
        ],
        lineLoads: [
          LineLoadSpec(
            id: 'LL-1',
            label: tr('2F Masonry Fire Partition', '2층 방화구획 조적벽'),
            floor: 2,
            x1M: 6.8,
            y1M: 0.0,
            x2M: 6.8,
            y2M: 14.4,
            loadKNm: 12.0,
            isLiveLoad: false,
          ),
        ],
        patchLoads: [
          PatchLoadSpec(
            id: 'PA-1',
            label: tr('3F Server Zone Surcharge', '3층 전산실 구역 할증'),
            floor: 3,
            bayX: 1,
            bayY: 0,
            extraLoadKNm2: 2.5,
            isLiveLoad: true,
          ),
        ],
        shearWalls: [
          ShearWallSpec(
            id: 'SW-1',
            label: tr('Core E/V Shear Wall (X)', '코어 E/V 전단벽 (X)'),
            axis: WallAxis.alongX,
            gridLineIndex: 1,
            bayIndex: 1,
            fromFloor: 1,
            toFloor: 5,
            thicknessMm: 300,
          ),
        ],
        rfiPins: [
          RfiPinSpec(
            id: 'RFI-01',
            title: tr('Check 3F Server Equipment Pad', '3F 전산실 장비 패드 보강 확인'),
            floor: 3,
            xM: 11.0,
            yM: 3.6,
            author: tr('Structural Eng.', '구조담당'),
          ),
        ],
      );

  static BuildingConfig get steelCommercial4F => BuildingConfig(
        name: tr('4F Steel (H-Beam) Commercial Office', '4층 철골(H형강) 상업·오피스'),
        system: StructuralSystem.steel,
        spansX: const [8.4, 8.4, 8.4],
        spansY: const [7.2, 6.0, 7.2],
        storyHeights: const [4.8, 4.2, 4.2, 4.2],
        slabThicknessMm: 150,
        material: MaterialSpec.byCode('SM355'),
        columnSection: SectionSpec.columnByCode('H-400x400x13x21'),
        beamXSection: SectionSpec.beamByCode('H-500x200x10x16'),
        beamYSection: SectionSpec.beamByCode('H-400x200x8x13'),
        supportType: SupportType.fixed,
        occupancy: OccupancyType.retail,
        sdlKNm2: 1.8,
        liveLoadKNm2: 4.0,
        includeSelfWeight: true,
        loadCombination: LoadCombinationType.ulsGravity,
        pointLoads: [
          PointLoadSpec(
            id: 'PL-3',
            label: tr('2F AHU Unit', '2층 공조기(AHU)'),
            floor: 2,
            xM: 12.6,
            yM: 10.2,
            loadKN: 110.0,
            isLiveLoad: false,
          ),
        ],
        memberOverrides: const {
          'GY2-2F': MemberOverride(memberTag: 'GY2-2F', pinnedEnds: true),
          'GY5-2F': MemberOverride(memberTag: 'GY5-2F', pinnedEnds: true),
        },
      );

  static BuildingConfig get rcApartment6F => BuildingConfig(
        name: tr('6F RC Residential Apartment', '6층 RC 공동주택 (주거)'),
        system: StructuralSystem.rc,
        spansX: const [6.0, 6.0, 6.0, 6.0],
        spansY: const [6.0, 6.0],
        storyHeights: const [3.6, 3.0, 3.0, 3.0, 3.0, 3.0],
        slabThicknessMm: 210,
        material: MaterialSpec.byCode('CONC-C24'),
        columnSection: SectionSpec.columnByCode('C-500x500'),
        beamXSection: SectionSpec.beamByCode('G-400x600'),
        beamYSection: SectionSpec.beamByCode('G-400x600'),
        supportType: SupportType.fixed,
        occupancy: OccupancyType.residential,
        sdlKNm2: 2.2,
        liveLoadKNm2: 2.0,
        includeSelfWeight: true,
        loadCombination: LoadCombinationType.ulsGravity,
        pointLoads: const [],
      );

  static BuildingConfig get steelDataCenter3F => BuildingConfig(
        name: tr('3F Long-Span Steel Data Center', '3층 대공간 철골 데이터센터'),
        system: StructuralSystem.steel,
        spansX: const [9.0, 10.2, 9.0],
        spansY: const [8.4, 8.4],
        storyHeights: const [5.4, 4.8, 4.8],
        slabThicknessMm: 200,
        material: MaterialSpec.byCode('SM355'),
        columnSection: SectionSpec.columnByCode('H-428x407x20x35'),
        beamXSection: SectionSpec.beamByCode('H-700x300x13x24'),
        beamYSection: SectionSpec.beamByCode('H-600x200x11x17'),
        supportType: SupportType.fixed,
        occupancy: OccupancyType.mechanical,
        sdlKNm2: 2.5,
        liveLoadKNm2: 7.5,
        includeSelfWeight: true,
        loadCombination: LoadCombinationType.ulsGravity,
        pointLoads: [
          PointLoadSpec(
            id: 'PL-4',
            label: tr('2F UPS Battery Bank', '2층 UPS 배터리 뱅크'),
            floor: 2,
            xM: 14.1,
            yM: 4.2,
            loadKN: 220.0,
            isLiveLoad: true,
          ),
          PointLoadSpec(
            id: 'PL-5',
            label: tr('3F Heavy Chiller', '3층 대형 Chiller'),
            floor: 3,
            xM: 14.1,
            yM: 12.6,
            loadKN: 180.0,
            isLiveLoad: false,
          ),
        ],
      );
}

enum MemberRole {
  column('Column', '기둥 (Column)'),
  beamX('Girder-X', 'X-거더 (Beam-X)'),
  beamY('Beam-Y', 'Y-보 (Beam-Y)');

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  const MemberRole(this._en, this._ko);
}

/// KDS 41 20 00 (RC) / KDS 41 30 00 (Steel) detailed member design code check result.
class CodeCheckDetail {
  final String codeStandard; // 'KDS 41 20 00 (RC)' or 'KDS 41 30 00 (Steel)'
  final String governingMode; // e.g., 'PMM 조합', '휨강도 (LTB)', '전단강도'
  final double axialCapacityKN; // phi * Pn
  final double momentCapacityKNm; // phi * Mn
  final double shearCapacityKN; // phi * Vn
  final double flexureRatio;
  final double shearRatio;
  final double pmmRatio; // Overall governing KDS 41 design ratio
  final double longTermDeflectionMm; // RC cracked/creep or steel service deflection
  final String formulaSummary;

  const CodeCheckDetail({
    required this.codeStandard,
    required this.governingMode,
    required this.axialCapacityKN,
    required this.momentCapacityKNm,
    required this.shearCapacityKN,
    required this.flexureRatio,
    required this.shearRatio,
    required this.pmmRatio,
    required this.longTermDeflectionMm,
    required this.formulaSummary,
  });

  double get governingRatio =>
      math.max(pmmRatio, math.max(flexureRatio, shearRatio));
}

/// 3D Structural FEM node.
class StructuralNode {
  final int id;
  final int ix;
  final int iy;
  final int iz;
  final double x;
  final double y;
  final double z;
  final bool isSupport;
  final double ux;
  final double uy;
  final double uz;
  final double rx;
  final double ry;
  final double rz;
  final double reactionX;
  final double reactionY;
  final double reactionZ;

  const StructuralNode({
    required this.id,
    required this.ix,
    required this.iy,
    required this.iz,
    required this.x,
    required this.y,
    required this.z,
    required this.isSupport,
    this.ux = 0,
    this.uy = 0,
    this.uz = 0,
    this.rx = 0,
    this.ry = 0,
    this.rz = 0,
    this.reactionX = 0,
    this.reactionY = 0,
    this.reactionZ = 0,
  });
}

/// Solved 1D frame element with internal force diagrams, elastic stresses & KDS 41 code check.
class MemberResult {
  final int id;
  final String tag;
  final MemberRole role;
  final int floor;
  final int startNodeId;
  final int endNodeId;
  final SectionSpec section;
  final bool pinnedEnds;
  final bool hasCustomOverride;
  final double lengthM;

  // Factored internal forces
  final double axialForceKN;
  final double maxShearKN;
  final double maxMomentKNm;
  final double distributedLoadKNm;

  // Elastic stresses (MPa)
  final double axialStressMPa;
  final double bendingStressMPa;
  final double shearStressMPa;
  final double combinedStressMPa;
  final double vonMisesStressMPa;
  final double stressLimitMPa;
  final double stressRatio;

  // KDS 41 Design Code Check
  final CodeCheckDetail codeCheck;

  // Deflection (mm)
  final double maxDeflectionMm;
  final double deflectionRatioDenom;

  // 17-station internal force diagrams (for 3D BMD/SFD overlays)
  final List<double> momentDiagramKNm;
  final List<double> shearDiagramKN;

  // Deformed centerline offsets in world coordinates
  final List<Vec3> deformedCurveOffsets;

  const MemberResult({
    required this.id,
    required this.tag,
    required this.role,
    required this.floor,
    required this.startNodeId,
    required this.endNodeId,
    required this.section,
    required this.pinnedEnds,
    required this.hasCustomOverride,
    required this.lengthM,
    required this.axialForceKN,
    required this.maxShearKN,
    required this.maxMomentKNm,
    required this.distributedLoadKNm,
    required this.axialStressMPa,
    required this.bendingStressMPa,
    required this.shearStressMPa,
    required this.combinedStressMPa,
    required this.vonMisesStressMPa,
    required this.stressLimitMPa,
    required this.stressRatio,
    required this.codeCheck,
    required this.maxDeflectionMm,
    required this.deflectionRatioDenom,
    required this.momentDiagramKNm,
    required this.shearDiagramKN,
    required this.deformedCurveOffsets,
  });

  double get codeRatio => codeCheck.governingRatio;
  bool get isSafe => codeRatio <= 1.0;
  bool get isWarning => codeRatio > 0.80 && codeRatio <= 1.0;
  bool get isOverstressed => codeRatio > 1.0;
}

/// 2D floor slab bay panel stress, punching shear & 4x4 contour result.
class SlabPanelResult {
  final String id;
  final int floor;
  final int bx;
  final int by;
  final double x0;
  final double y0;
  final double x1;
  final double y1;
  final double z;
  final double factoredLoadKNm2;
  final double maxMomentKNmPerM;
  final double maxStressMPa;
  final double stressRatio;
  final double punchingShearRatio;
  final double maxDeflectionMm;
  final bool liveLoaded;
  final List<List<double>> contourRatios;

  const SlabPanelResult({
    required this.id,
    required this.floor,
    required this.bx,
    required this.by,
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.z,
    required this.factoredLoadKNm2,
    required this.maxMomentKNmPerM,
    required this.maxStressMPa,
    required this.stressRatio,
    required this.punchingShearRatio,
    required this.maxDeflectionMm,
    required this.liveLoaded,
    required this.contourRatios,
  });
}

/// QA/QC Gate 1~3 verification report aligned with BEP Section 8.
class QaQcReport {
  final bool gate1TopologyPass;
  final int freeNodesCount;
  final int duplicateNodesCount;
  final bool gate2LoadsPass;
  final double totalSelfWeightKN;
  final double totalSdlKN;
  final double totalLiveKN;
  final double totalPointLoadKN;
  final double totalLineLoadKN;
  final double totalPatchLoadKN;
  final double totalFactoredLoadKN;
  final double totalSupportReactionKN;
  final double equilibriumErrorPercent;
  final double totalLateralLoadKN;
  final double totalLateralReactionKN;
  final double lateralEquilibriumErrorPercent;
  final bool gate3EquilibriumPass;
  final bool gate3StressPass;
  final bool gate3DeflectionPass;
  final bool gate3DriftPass;
  final int overstressedMemberCount;
  final int warningMemberCount;
  final double maxPunchingShearRatio;
  final double maxDriftRatio;
  final double maxPDeltaTheta;

  const QaQcReport({
    required this.gate1TopologyPass,
    required this.freeNodesCount,
    required this.duplicateNodesCount,
    required this.gate2LoadsPass,
    required this.totalSelfWeightKN,
    required this.totalSdlKN,
    required this.totalLiveKN,
    required this.totalPointLoadKN,
    required this.totalLineLoadKN,
    required this.totalPatchLoadKN,
    required this.totalFactoredLoadKN,
    required this.totalSupportReactionKN,
    required this.equilibriumErrorPercent,
    this.totalLateralLoadKN = 0.0,
    this.totalLateralReactionKN = 0.0,
    this.lateralEquilibriumErrorPercent = 0.0,
    required this.gate3EquilibriumPass,
    required this.gate3StressPass,
    required this.gate3DeflectionPass,
    this.gate3DriftPass = true,
    required this.overstressedMemberCount,
    required this.warningMemberCount,
    required this.maxPunchingShearRatio,
    this.maxDriftRatio = 0.0,
    this.maxPDeltaTheta = 0.0,
  });

  bool get allPassed =>
      gate1TopologyPass &&
      gate2LoadsPass &&
      gate3EquilibriumPass &&
      gate3StressPass &&
      gate3DeflectionPass &&
      gate3DriftPass;
}

/// Material quantity takeoff summary for before/after retrofit cost comparison.
class MaterialTakeoff {
  final double frameVolumeM3;
  final double slabVolumeM3;
  final double steelWeightTon;
  final double concreteVolumeM3;

  const MaterialTakeoff({
    required this.frameVolumeM3,
    required this.slabVolumeM3,
    required this.steelWeightTon,
    required this.concreteVolumeM3,
  });
}

/// Snapshot of a prior design alternative for Before vs After comparison.
class BaselineSnapshot {
  final String label;
  final double maxCodeRatio;
  final double maxStressRatio;
  final double maxDeflectionMm;
  final int overstressedCount;
  final MaterialTakeoff takeoff;

  const BaselineSnapshot({
    required this.label,
    required this.maxCodeRatio,
    required this.maxStressRatio,
    required this.maxDeflectionMm,
    required this.overstressedCount,
    required this.takeoff,
  });

  factory BaselineSnapshot.fromResult(String label, SimulationResult r) =>
      BaselineSnapshot(
        label: label,
        maxCodeRatio: r.maxCodeRatio,
        maxStressRatio: r.maxStressRatio,
        maxDeflectionMm: r.maxDeflectionMm,
        overstressedCount: r.qaQc.overstressedMemberCount,
        takeoff: r.takeoff,
      );
}

/// Complete structural FEM simulation output.
class SimulationResult {
  final BuildingConfig config;
  final List<StructuralNode> nodes;
  final List<MemberResult> members;
  final List<SlabPanelResult> slabs;
  final List<ShearWallResult> shearWalls;
  final List<StoryDriftResult> storyDrifts;
  final QaQcReport qaQc;
  final MaterialTakeoff takeoff;
  final double maxCodeRatio;
  final double maxStressRatio;
  final double maxCombinedStressMPa;
  final double maxVonMisesMPa;
  final double maxDeflectionMm;
  final double maxMomentKNm;
  final double maxShearKN;
  final MemberResult? criticalMember;
  final double solveTimeMs;
  final String solverEngineLabel;
  final bool pDeltaApplied;

  const SimulationResult({
    required this.config,
    required this.nodes,
    required this.members,
    required this.slabs,
    this.shearWalls = const [],
    this.storyDrifts = const [],
    required this.qaQc,
    required this.takeoff,
    required this.maxCodeRatio,
    required this.maxStressRatio,
    required this.maxCombinedStressMPa,
    required this.maxVonMisesMPa,
    required this.maxDeflectionMm,
    required this.maxMomentKNm,
    required this.maxShearKN,
    required this.criticalMember,
    required this.solveTimeMs,
    this.solverEngineLabel = 'Dart Banded FEM',
    this.pDeltaApplied = false,
  });
}

/// Lightweight 3D vector helper.
class Vec3 {
  final double x;
  final double y;
  final double z;

  const Vec3(this.x, this.y, this.z);

  Vec3 operator +(Vec3 o) => Vec3(x + o.x, y + o.y, z + o.z);
  Vec3 operator -(Vec3 o) => Vec3(x - o.x, y - o.y, z - o.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double get length => math.sqrt(x * x + y * y + z * z);

  Vec3 normalized() {
    final len = length;
    if (len < 1e-12) return const Vec3(0, 0, 0);
    return Vec3(x / len, y / len, z / len);
  }

  double dot(Vec3 o) => x * o.x + y * o.y + z * o.z;

  Vec3 cross(Vec3 o) => Vec3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );
}
