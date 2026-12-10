import '../engine/app_l10n.dart';

/// Orientation axis of a 2D Q4 Shell Shear Wall panel.
enum WallAxis {
  alongX('Shear Wall (X)', 'X방향 전단벽'),
  alongY('Shear Wall (Y)', 'Y방향 전단벽');

  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  const WallAxis(this._en, this._ko);
}

/// Core / Structural Shear Wall specification modeled as 4-node Q4 Shell Finite Elements.
class ShearWallSpec {
  final String id;
  final String label;
  final WallAxis axis;
  final int gridLineIndex; // iy if alongX, ix if alongY
  final int bayIndex; // bx if alongX, by if alongY
  final int fromFloor; // 1..stories
  final int toFloor; // fromFloor..stories
  final double thicknessMm; // 180..500mm

  const ShearWallSpec({
    required this.id,
    required this.label,
    required this.axis,
    required this.gridLineIndex,
    required this.bayIndex,
    required this.fromFloor,
    required this.toFloor,
    this.thicknessMm = 300.0,
  });

  ShearWallSpec copyWith({
    int? gridLineIndex,
    int? bayIndex,
    int? fromFloor,
    int? toFloor,
    double? thicknessMm,
  }) {
    return ShearWallSpec(
      id: id,
      label: label,
      axis: axis,
      gridLineIndex: gridLineIndex ?? this.gridLineIndex,
      bayIndex: bayIndex ?? this.bayIndex,
      fromFloor: fromFloor ?? this.fromFloor,
      toFloor: toFloor ?? this.toFloor,
      thicknessMm: thicknessMm ?? this.thicknessMm,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'axis': axis.name,
        'gridLineIndex': gridLineIndex,
        'bayIndex': bayIndex,
        'fromFloor': fromFloor,
        'toFloor': toFloor,
        'thicknessMm': thicknessMm,
      };

  factory ShearWallSpec.fromJson(Map<String, dynamic> json) => ShearWallSpec(
        id: json['id'] as String,
        label: json['label'] as String,
        axis: WallAxis.values.firstWhere(
          (e) => e.name == json['axis'],
          orElse: () => WallAxis.alongX,
        ),
        gridLineIndex: (json['gridLineIndex'] as num).toInt(),
        bayIndex: (json['bayIndex'] as num).toInt(),
        fromFloor: (json['fromFloor'] as num).toInt(),
        toFloor: (json['toFloor'] as num).toInt(),
        thicknessMm: ((json['thicknessMm'] as num?) ?? 300.0).toDouble(),
      );
}

/// Solved 2D Q4 Shell Shear Wall stress & KDS 41 20 00 shear capacity result per story.
class ShearWallResult {
  final String wallId;
  final String label;
  final WallAxis axis;
  final int floor;
  final double x0;
  final double y0;
  final double x1;
  final double y1;
  final double z0;
  final double z1;
  final double thicknessMm;
  final double shearForceKN;
  final double shearStressMPa;
  final double shearCapacityKN;
  final double utilizationRatio;

  const ShearWallResult({
    required this.wallId,
    required this.label,
    required this.axis,
    required this.floor,
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.z0,
    required this.z1,
    required this.thicknessMm,
    required this.shearForceKN,
    required this.shearStressMPa,
    required this.shearCapacityKN,
    required this.utilizationRatio,
  });
}

/// KDS 41 17 00 Seismic (ELF/RSA) & KDS 41 12 00 Wind + P-Delta + Cracked RC + Winkler Soil Spring config.
class LateralLoadConfig {
  final double seismicZoneFactor; // S: 0.22 (Zone 1), 0.14 (Zone 2)
  final double siteAmplification; // Fa: 1.2 (S2) ~ 1.6 (S4)
  final double importanceFactor; // IE: 1.0 / 1.2 / 1.5
  final double responseModR; // R: 3.0 ~ 8.0
  final double basicWindSpeedMs; // V0: 26 (Seoul) ~ 44 (Jeju) m/s
  final bool enablePDelta; // 2nd-order geometric stiffness P-Delta
  final bool useCrackedRcStiffness; // KDS 41 17 00: 0.35Ig beams, 0.70Ig columns
  final double soilSpringKsMNm3; // 0 = rigid support; >0 (e.g. 25 MN/m³) = Winkler soil spring
  final double footingPadAreaM2; // Tributary footing pad area per column (m²)
  final bool enableTBeamFlange; // KDS 41 20 00 RC monolithic slab effective T-beam flange inertia
  final double rigidZoneFactor; // 0.0..1.0 beam-column joint panel-zone rigid end offset factor
  final bool enableRigidDiaphragm; // Floor in-plane rigid diaphragm coupling across story nodes

  const LateralLoadConfig({
    this.seismicZoneFactor = 0.22,
    this.siteAmplification = 1.4,
    this.importanceFactor = 1.2,
    this.responseModR = 5.0,
    this.basicWindSpeedMs = 26.0,
    this.enablePDelta = true,
    this.useCrackedRcStiffness = false,
    this.soilSpringKsMNm3 = 0.0,
    this.footingPadAreaM2 = 4.84,
    this.enableTBeamFlange = false,
    this.rigidZoneFactor = 0.0,
    this.enableRigidDiaphragm = false,
  });

  bool get hasWinklerSoilSpring => soilSpringKsMNm3 > 0.01;

  LateralLoadConfig copyWith({
    double? seismicZoneFactor,
    double? siteAmplification,
    double? importanceFactor,
    double? responseModR,
    double? basicWindSpeedMs,
    bool? enablePDelta,
    bool? useCrackedRcStiffness,
    double? soilSpringKsMNm3,
    double? footingPadAreaM2,
    bool? enableTBeamFlange,
    double? rigidZoneFactor,
    bool? enableRigidDiaphragm,
  }) {
    return LateralLoadConfig(
      seismicZoneFactor: seismicZoneFactor ?? this.seismicZoneFactor,
      siteAmplification: siteAmplification ?? this.siteAmplification,
      importanceFactor: importanceFactor ?? this.importanceFactor,
      responseModR: responseModR ?? this.responseModR,
      basicWindSpeedMs: basicWindSpeedMs ?? this.basicWindSpeedMs,
      enablePDelta: enablePDelta ?? this.enablePDelta,
      useCrackedRcStiffness:
          useCrackedRcStiffness ?? this.useCrackedRcStiffness,
      soilSpringKsMNm3: soilSpringKsMNm3 ?? this.soilSpringKsMNm3,
      footingPadAreaM2: footingPadAreaM2 ?? this.footingPadAreaM2,
      enableTBeamFlange: enableTBeamFlange ?? this.enableTBeamFlange,
      rigidZoneFactor: rigidZoneFactor ?? this.rigidZoneFactor,
      enableRigidDiaphragm: enableRigidDiaphragm ?? this.enableRigidDiaphragm,
    );
  }

  Map<String, dynamic> toJson() => {
        'seismicZoneFactor': seismicZoneFactor,
        'siteAmplification': siteAmplification,
        'importanceFactor': importanceFactor,
        'responseModR': responseModR,
        'basicWindSpeedMs': basicWindSpeedMs,
        'enablePDelta': enablePDelta,
        'useCrackedRcStiffness': useCrackedRcStiffness,
        'soilSpringKsMNm3': soilSpringKsMNm3,
        'footingPadAreaM2': footingPadAreaM2,
        'enableTBeamFlange': enableTBeamFlange,
        'rigidZoneFactor': rigidZoneFactor,
        'enableRigidDiaphragm': enableRigidDiaphragm,
      };

  factory LateralLoadConfig.fromJson(Map<String, dynamic> json) =>
      LateralLoadConfig(
        seismicZoneFactor:
            ((json['seismicZoneFactor'] as num?) ?? 0.22).toDouble(),
        siteAmplification:
            ((json['siteAmplification'] as num?) ?? 1.4).toDouble(),
        importanceFactor:
            ((json['importanceFactor'] as num?) ?? 1.2).toDouble(),
        responseModR: ((json['responseModR'] as num?) ?? 5.0).toDouble(),
        basicWindSpeedMs:
            ((json['basicWindSpeedMs'] as num?) ?? 26.0).toDouble(),
        enablePDelta: (json['enablePDelta'] as bool?) ?? true,
        useCrackedRcStiffness:
            (json['useCrackedRcStiffness'] as bool?) ?? false,
        soilSpringKsMNm3:
            ((json['soilSpringKsMNm3'] as num?) ?? 0.0).toDouble(),
        footingPadAreaM2:
            ((json['footingPadAreaM2'] as num?) ?? 4.84).toDouble(),
        enableTBeamFlange: (json['enableTBeamFlange'] as bool?) ?? false,
        rigidZoneFactor:
            ((json['rigidZoneFactor'] as num?) ?? 0.0).toDouble(),
        enableRigidDiaphragm: (json['enableRigidDiaphragm'] as bool?) ?? false,
      );
}

/// Per-story lateral response, KDS 41 17 00 drift check, and P-Delta stability coefficient theta.
class StoryDriftResult {
  final int floor;
  final double storyHeightM;
  final double lateralForceKN;
  final double cumulativeShearKN;
  final double avgLateralDispMm;
  final double interStoryDriftMm;
  final double driftRatio; // delta / h
  final double allowableDriftRatio; // KDS 41 17 00 (0.015 or 0.020)
  final double pDeltaTheta; // P * delta / (V * h)

  const StoryDriftResult({
    required this.floor,
    required this.storyHeightM,
    required this.lateralForceKN,
    required this.cumulativeShearKN,
    required this.avgLateralDispMm,
    required this.interStoryDriftMm,
    required this.driftRatio,
    this.allowableDriftRatio = 0.015,
    required this.pDeltaTheta,
  });

  bool get isDriftPass => driftRatio <= allowableDriftRatio;
}

/// ISO 19650 3D RFI (Request For Information) issue pin attached to the 3D BIM model.
class RfiPinSpec {
  final String id;
  final String title;
  final int floor;
  final double xM;
  final double yM;
  final String author;
  final bool resolved;

  const RfiPinSpec({
    required this.id,
    required this.title,
    required this.floor,
    required this.xM,
    required this.yM,
    this.author = 'BIM 코디네이터',
    this.resolved = false,
  });

  RfiPinSpec copyWith({
    String? title,
    int? floor,
    double? xM,
    double? yM,
    bool? resolved,
  }) {
    return RfiPinSpec(
      id: id,
      title: title ?? this.title,
      floor: floor ?? this.floor,
      xM: xM ?? this.xM,
      yM: yM ?? this.yM,
      author: author,
      resolved: resolved ?? this.resolved,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'floor': floor,
        'xM': xM,
        'yM': yM,
        'author': author,
        'resolved': resolved,
      };

  factory RfiPinSpec.fromJson(Map<String, dynamic> json) => RfiPinSpec(
        id: json['id'] as String,
        title: json['title'] as String,
        floor: (json['floor'] as num).toInt(),
        xM: (json['xM'] as num).toDouble(),
        yM: (json['yM'] as num).toDouble(),
        author: (json['author'] as String?) ?? 'BIM 코디네이터',
        resolved: (json['resolved'] as bool?) ?? false,
      );
}
