import 'dart:math' as math;

import '../engine/app_l10n.dart';
import 'structural_models.dart';

/// Supported engineering unit systems for commercial international/domestic workflows.
enum UnitSystem {
  si('SI (kN · mm · MPa)', 'kN', 'mm', 'MPa', 'm', 'kN/m²'),
  metricTonf('Metric (tonf · cm · kgf/cm²)', 'tonf', 'cm', 'kgf/cm²', 'm', 'kgf/m²'),
  usImperial('US (kip · in · ksi)', 'kip', 'in', 'ksi', 'ft', 'psf');

  final String label;
  final String forceUnit;
  final String dispUnit;
  final String stressUnit;
  final String lengthUnit;
  final String pressureUnit;

  const UnitSystem(
    this.label,
    this.forceUnit,
    this.dispUnit,
    this.stressUnit,
    this.lengthUnit,
    this.pressureUnit,
  );
}

/// Floor slab opening (stairwell, elevator shaft, equipment hoistway) modeled in Plate Shell FEM.
class SlabOpening {
  final String id;
  final String label;
  final int floor; // 0 = all floors, or 1..stories
  final double xM; // center X (m)
  final double yM; // center Y (m)
  final double widthM;
  final double depthM;

  const SlabOpening({
    required this.id,
    required this.label,
    required this.floor,
    required this.xM,
    required this.yM,
    required this.widthM,
    required this.depthM,
  });

  bool containsPoint(double px, double py) {
    return (px - xM).abs() <= widthM * 0.5 && (py - yM).abs() <= depthM * 0.5;
  }

  double distanceToEdge(double px, double py) {
    final dx = math.max(0.0, (px - xM).abs() - widthM * 0.5);
    final dy = math.max(0.0, (py - yM).abs() - depthM * 0.5);
    return math.sqrt(dx * dx + dy * dy);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'floor': floor,
        'xM': xM,
        'yM': yM,
        'widthM': widthM,
        'depthM': depthM,
      };

  factory SlabOpening.fromJson(Map<String, dynamic> json) => SlabOpening(
        id: (json['id'] as String?) ?? 'OPN-1',
        label: (json['label'] as String?) ?? '계단실 개구부',
        floor: ((json['floor'] as num?) ?? 0).toInt(),
        xM: ((json['xM'] as num?) ?? 3.6).toDouble(),
        yM: ((json['yM'] as num?) ?? 3.6).toDouble(),
        widthM: ((json['widthM'] as num?) ?? 2.4).toDouble(),
        depthM: ((json['depthM'] as num?) ?? 2.4).toDouble(),
      );
}

/// 2-Point real-world scale calibration for imported PDF / image blueprints.
class BlueprintCalibration {
  final double p1NormX; // 0..1 on blueprint overlay
  final double p1NormY;
  final double p2NormX;
  final double p2NormY;
  final double realDistanceM;
  final bool isCalibrated;

  const BlueprintCalibration({
    this.p1NormX = 0.15,
    this.p1NormY = 0.50,
    this.p2NormX = 0.55,
    this.p2NormY = 0.50,
    this.realDistanceM = 7.2,
    this.isCalibrated = false,
  });

  double get normalizedSpan {
    final dx = p2NormX - p1NormX;
    final dy = p2NormY - p1NormY;
    return math.max(0.02, math.sqrt(dx * dx + dy * dy));
  }

  /// Implied total blueprint width (m) when calibrated against the 2 picked reference points.
  double get impliedTotalWidthM => (realDistanceM / normalizedSpan).clamp(4.0, 120.0);

  BlueprintCalibration copyWith({
    double? p1NormX,
    double? p1NormY,
    double? p2NormX,
    double? p2NormY,
    double? realDistanceM,
    bool? isCalibrated,
  }) =>
      BlueprintCalibration(
        p1NormX: p1NormX ?? this.p1NormX,
        p1NormY: p1NormY ?? this.p1NormY,
        p2NormX: p2NormX ?? this.p2NormX,
        p2NormY: p2NormY ?? this.p2NormY,
        realDistanceM: realDistanceM ?? this.realDistanceM,
        isCalibrated: isCalibrated ?? this.isCalibrated,
      );
}

/// Waypoint along an equipment rigging / moving load path on a target floor.
class PathWaypoint {
  final double xM;
  final double yM;
  final String label;

  const PathWaypoint({
    required this.xM,
    required this.yM,
    this.label = '',
  });

  Map<String, dynamic> toJson() => {'xM': xM, 'yM': yM, 'label': label};

  factory PathWaypoint.fromJson(Map<String, dynamic> json) => PathWaypoint(
        xM: ((json['xM'] as num?) ?? 0.0).toDouble(),
        yM: ((json['yM'] as num?) ?? 0.0).toDouble(),
        label: (json['label'] as String?) ?? '',
      );
}

class MovingPathStepResult {
  final int stepIndex;
  final double distanceFromStartM;
  final double xM;
  final double yM;
  final double thresholdPercent;
  final double slabBendingRatio;
  final double punchingShearRatio;
  final double beamRatio;
  final bool insideOpening;

  const MovingPathStepResult({
    required this.stepIndex,
    required this.distanceFromStartM,
    required this.xM,
    required this.yM,
    required this.thresholdPercent,
    required this.slabBendingRatio,
    required this.punchingShearRatio,
    required this.beamRatio,
    required this.insideOpening,
  });

  bool get isSafe => !insideOpening && thresholdPercent <= 85.0;
  bool get isCaution => !insideOpening && thresholdPercent > 85.0 && thresholdPercent <= 100.0;
  bool get isDanger => insideOpening || thresholdPercent > 100.0;
}

class MovingPathAnalysisResult {
  final String objectName;
  final int floor;
  final double weightKg;
  final double totalPathLengthM;
  final List<MovingPathStepResult> steps;
  final MovingPathStepResult criticalStep;
  final bool isEntirePathSafe;
  final String engineeringSummary;
  final String plainLanguageVerdict;

  const MovingPathAnalysisResult({
    required this.objectName,
    required this.floor,
    required this.weightKg,
    required this.totalPathLengthM,
    required this.steps,
    required this.criticalStep,
    required this.isEntirePathSafe,
    required this.engineeringSummary,
    required this.plainLanguageVerdict,
  });
}

/// True 2D Mindlin-Reissner Q4 Plate Shell FEM result for a specific target floor slab.
class PlateSlabFemResult {
  final int floor;
  final int nx; // number of element divisions in X
  final int ny; // number of element divisions in Y
  final double totalWidthX;
  final double totalDepthY;
  final List<List<double>> deflectionMmGrid; // (ny+1) x (nx+1)
  final List<List<double>> stressMpaGrid; // (ny+1) x (nx+1)
  final List<List<bool>> activeCellMask; // ny x nx (false inside openings)
  final double maxDeflectionMm;
  final double maxPlateStressMpa;
  final double maxDeflectionXM;
  final double maxDeflectionYM;
  final double allowableDeflectionMm;
  final int openingCount;
  final String solverLabel;

  const PlateSlabFemResult({
    required this.floor,
    required this.nx,
    required this.ny,
    required this.totalWidthX,
    required this.totalDepthY,
    required this.deflectionMmGrid,
    required this.stressMpaGrid,
    required this.activeCellMask,
    required this.maxDeflectionMm,
    required this.maxPlateStressMpa,
    required this.maxDeflectionXM,
    required this.maxDeflectionYM,
    required this.allowableDeflectionMm,
    required this.openingCount,
    required this.solverLabel,
  });

  double get deflectionRatio =>
      allowableDeflectionMm > 0 ? maxDeflectionMm / allowableDeflectionMm : 0.0;
}

/// Natural vibration mode of the building / floor system.
class ModalModeInfo {
  final int modeNumber;
  final double frequencyHz;
  final double periodSec;
  final String dominantDirection; // e.g. 'X 방향 횡진동', 'Y 방향 횡진동', '바닥 수직 진동'
  final List<double> normalizedStoryProfile; // length = stories

  const ModalModeInfo({
    required this.modeNumber,
    required this.frequencyHz,
    required this.periodSec,
    required this.dominantDirection,
    required this.normalizedStoryProfile,
  });
}

/// Modal & AISC Design Guide 11 / KDS 41 Floor Vibration & Equipment Resonance result.
class ModalVibrationResult {
  final List<ModalModeInfo> buildingModes;
  final double floorNaturalFreqHz;
  final double equipmentOperatingRpm;
  final double equipmentFreqHz;
  final double resonanceRatio; // equipmentFreqHz / floorNaturalFreqHz
  final bool isResonanceRisk;
  final double walkingPeakAccelPercentG; // AISC DG11 ap/g (%)
  final double allowableAccelPercentG; // 0.5% office, 0.25% sensitive lab/MRI
  final bool passesComfortCriterion;
  final String solverBackend;
  final String plainLanguageSummary;

  const ModalVibrationResult({
    required this.buildingModes,
    required this.floorNaturalFreqHz,
    required this.equipmentOperatingRpm,
    required this.equipmentFreqHz,
    required this.resonanceRatio,
    required this.isResonanceRisk,
    required this.walkingPeakAccelPercentG,
    required this.allowableAccelPercentG,
    required this.passesComfortCriterion,
    required this.solverBackend,
    required this.plainLanguageSummary,
  });

  double get fundamentalPeriodSec =>
      buildingModes.isNotEmpty ? buildingModes.first.periodSec : 0.0;
}

/// Per-combination summary inside the all-combination KDS 41 Envelope analysis.
class ComboEnvelopeEntry {
  final LoadCombinationType combo;
  final String shortCode;
  final double maxCodeRatio;
  final double maxDeflectionMm;
  final double maxDriftRatio;
  final int overstressedCount;
  final String criticalMemberId;

  const ComboEnvelopeEntry({
    required this.combo,
    required this.shortCode,
    required this.maxCodeRatio,
    required this.maxDeflectionMm,
    required this.maxDriftRatio,
    required this.overstressedCount,
    required this.criticalMemberId,
  });
}

/// Global KDS 41 All-Combination Envelope (LC1~LC7) result.
class EnvelopeAnalysisResult {
  final List<ComboEnvelopeEntry> entries;
  final ComboEnvelopeEntry governingCombo;
  final Map<String, double> memberMaxRatio;
  final Map<String, String> memberGoverningCombo;
  final double worstCodeRatio;
  final double worstDeflectionMm;
  final double worstDriftRatio;
  final int totalUniqueOverstressed;

  const EnvelopeAnalysisResult({
    required this.entries,
    required this.governingCombo,
    required this.memberMaxRatio,
    required this.memberGoverningCombo,
    required this.worstCodeRatio,
    required this.worstDeflectionMm,
    required this.worstDriftRatio,
    required this.totalUniqueOverstressed,
  });
}

/// Pairwise spacing / collision check warning between multiple objects on the same floor.
class ObjectClearanceWarning {
  final String objectAId;
  final String objectAName;
  final String objectBId;
  final String objectBName;
  final int floor;
  final double edgeClearanceM; // < 0 means overlapping!
  final bool isOverlapping;
  final String message;

  const ObjectClearanceWarning({
    required this.objectAId,
    required this.objectAName,
    required this.objectBId,
    required this.objectBName,
    required this.floor,
    required this.edgeClearanceM,
    required this.isOverlapping,
    required this.message,
  });
}

/// Non-expert plain-language safety grade.
enum SimpleSafetyGrade {
  safe('Safe', '안전', 'Safe to operate and install with margin', '안심하고 사용·설치할 수 있습니다'),
  caution('Caution', '주의', 'Near limit — relocating or reinforcing recommended', '한계에 가까워 위치 조정이나 보강을 권장합니다'),
  danger('Danger', '위험', 'High risk of cracking or failure if installed as-is', '현재 상태로 설치 시 균열·파손 위험이 높습니다');

  final String _badgeEn;
  final String _badgeKo;
  final String _taglineEn;
  final String _taglineKo;

  String get badge => tr(_badgeEn, _badgeKo);
  String get tagline => tr(_taglineEn, _taglineKo);

  const SimpleSafetyGrade(
    this._badgeEn,
    this._badgeKo,
    this._taglineEn,
    this._taglineKo,
  );
}

class PlainLanguageMetricCard {
  final String simpleTitle;
  final String technicalTerm;
  final String simpleValue;
  final String everydayAnalogy;
  final SimpleSafetyGrade grade;
  final double meterPercent; // 0..150

  const PlainLanguageMetricCard({
    required this.simpleTitle,
    required this.technicalTerm,
    required this.simpleValue,
    required this.everydayAnalogy,
    required this.grade,
    required this.meterPercent,
  });
}

class PlainLanguageReport {
  final int safetyScore; // 0..100
  final SimpleSafetyGrade overallGrade;
  final String headline;
  final String oneMinuteSummary;
  final List<PlainLanguageMetricCard> metricCards;
  final List<String> easyActionSteps;
  final List<({String term, String plainMeaning})> glossary;

  const PlainLanguageReport({
    required this.safetyScore,
    required this.overallGrade,
    required this.headline,
    required this.oneMinuteSummary,
    required this.metricCards,
    required this.easyActionSteps,
    required this.glossary,
  });
}
