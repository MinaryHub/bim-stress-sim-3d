import '../models/structural_models.dart';
import 'envelope_and_path_analyzer.dart';
import 'fem_solver.dart';
import 'modal_vibration_analyzer.dart';
import 'object_placement_analyzer.dart';
import 'plain_language_explainer.dart';
import 'plate_slab_fem.dart';

/// Immutable, isolate-sendable input for one full re-analysis pass.
///
/// All fields are plain data so the request can be shipped to a background
/// isolate with `compute()` (or evaluated synchronously on web / in tests).
class AnalysisRequest {
  /// Effective configuration (load-scale multiplier already applied).
  final BuildingConfig config;
  final List<SlabOpening> openings;
  final double equipmentRpm;
  final int? floorFilter;
  final EnvelopeAnalysisResult? envelopeResult;
  final MovingPathAnalysisResult? movingPathResult;

  /// When set, the frame FEM solve is skipped and this result is reused
  /// (e.g. only openings / RPM / floor isolation changed).
  final SimulationResult? reuseResult;

  const AnalysisRequest({
    required this.config,
    this.openings = const [],
    this.equipmentRpm = 0.0,
    this.floorFilter,
    this.envelopeResult,
    this.movingPathResult,
    this.reuseResult,
  });
}

/// Complete output of [runAnalysisPipeline]: frame FEM + every derived
/// commercial analytic shown by the UI.
class AnalysisBundle {
  final SimulationResult result;
  final List<ObjectThresholdAssessment> objectAssessments;
  final PlateSlabFemResult plateResult;
  final ModalVibrationResult modalResult;
  final List<ObjectClearanceWarning> clearanceWarnings;
  final PlainLanguageReport plainReport;

  /// Wall-clock time of the whole pipeline (frame solve + analytics).
  final double pipelineMs;

  const AnalysisBundle({
    required this.result,
    required this.objectAssessments,
    required this.plateResult,
    required this.modalResult,
    required this.clearanceWarnings,
    required this.plainReport,
    required this.pipelineMs,
  });
}

/// Floor used for the plate FEM / vibration panel.
int analysisTargetFloor(BuildingConfig cfg, int? floorFilter) {
  if (cfg.placedObjects.isNotEmpty) {
    return cfg.placedObjects.last.floor.clamp(1, cfg.stories);
  }
  return (floorFilter ?? (cfg.stories >= 3 ? 3 : 1)).clamp(1, cfg.stories);
}

/// Pure top-level function (required by `compute`) running the frame FEM
/// solve plus plate FEM, modal vibration, object thresholds, clearance and the
/// plain-language report.
AnalysisBundle runAnalysisPipeline(AnalysisRequest req) {
  final sw = Stopwatch()..start();
  final cfg = req.config;
  final solved = req.reuseResult ?? StructuralFemSolver.solve(cfg);

  final objectAssessments = ObjectPlacementAnalyzer.evaluateAll(
    config: cfg,
    currentResult: solved,
  );
  final plate = PlateSlabFemSolver.solveFloorSlab(
    config: cfg,
    targetFloor: analysisTargetFloor(cfg, req.floorFilter),
    openings: req.openings,
    nx: 10,
    ny: 8,
  );
  final modal = ModalVibrationAnalyzer.analyze(
    config: cfg,
    plateResult: plate,
    equipmentOperatingRpm: req.equipmentRpm,
  );
  final clearance = EnvelopeAndPathAnalyzer.checkObjectClearances(
    cfg.placedObjects,
  );
  final plain = PlainLanguageExplainer.explain(
    result: solved,
    objectAssessments: objectAssessments,
    plateResult: plate,
    modalResult: modal,
    envelopeResult: req.envelopeResult,
    movingPathResult: req.movingPathResult,
    clearanceWarnings: clearance,
  );

  return AnalysisBundle(
    result: solved,
    objectAssessments: objectAssessments,
    plateResult: plate,
    modalResult: modal,
    clearanceWarnings: clearance,
    plainReport: plain,
    pipelineMs: sw.elapsedMicroseconds / 1000.0,
  );
}

/// Isolate entry point for the all-combination (LC1~LC7) envelope.
EnvelopeAnalysisResult runEnvelopeAnalysis(BuildingConfig config) =>
    EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(config);

/// Isolate-sendable request for the equipment moving-path check.
class MovingPathRequest {
  final BuildingConfig config;
  final PlacedObjectSpec object;
  final List<PathWaypoint> waypoints;
  final List<SlabOpening> openings;
  final int sampleSteps;

  const MovingPathRequest({
    required this.config,
    required this.object,
    required this.waypoints,
    this.openings = const [],
    this.sampleSteps = 8,
  });
}

/// Isolate entry point for the moving load path simulation.
MovingPathAnalysisResult runMovingPathAnalysis(MovingPathRequest req) =>
    EnvelopeAndPathAnalyzer.analyzeMovingPath(
      config: req.config,
      object: req.object,
      waypoints: req.waypoints,
      openings: req.openings,
      sampleSteps: req.sampleSteps,
    );
