import 'dart:isolate';
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'engineer_handoff_packager.dart';
import 'envelope_and_path_analyzer.dart';
import 'plate_slab_fem.dart';
import 'rsa_and_vv_engine.dart';
import 'smart_auto_fixer.dart';

/// Non-blocking background solver pipeline using Dart [Isolate.run] so heavy CAE tasks
/// (LC1~LC7 full envelope, high-resolution Mindlin-Reissner Q4 plate FEM, Floor Safe-Zone
/// Heatmaps, VE section optimization, V&V benchmarks, and Engineer .zip bundles) never block 60 FPS UI.
class AsyncSolverPipeline {
  AsyncSolverPipeline._();

  static int _safeZoneGen = 0;
  static int _envelopeGen = 0;

  /// Offloads full LC1~LC7 envelope analysis to a background Isolate with stale-request cancellation.
  static Future<EnvelopeAnalysisResult?> solveAllCombosEnvelopeAsync(
    BuildingConfig config,
  ) async {
    final gen = ++_envelopeGen;
    final lang = AppL10n.lang;
    final res = await Isolate.run(() {
      AppL10n.setLang(lang);
      return EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(config);
    });
    if (gen != _envelopeGen) return null;
    return res;
  }

  /// Offloads high-resolution 2D Mindlin-Reissner Q4 Plate Shell FEM to a background Isolate.
  static Future<PlateSlabFemResult> solveFloorSlabAsync({
    required BuildingConfig config,
    required int targetFloor,
    List<SlabOpening> openings = const [],
    int nx = 16,
    int ny = 12,
  }) {
    return Isolate.run(
      () => PlateSlabFemSolver.solveFloorSlab(
        config: config,
        targetFloor: targetFloor,
        openings: openings,
        nx: nx,
        ny: ny,
      ),
    );
  }

  /// Offloads 2D Floor Safe-Zone Heatmap evaluation with automatic stale-result dropping.
  static Future<FloorSafeZoneMap?> computeFloorSafeZoneMapAsync({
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
  }) async {
    final gen = ++_safeZoneGen;
    final res = await Isolate.run(
      () => SmartAutoFixer.computeFloorSafeZoneMap(
        config: config,
        baseResult: baseResult,
        floor: floor,
        weightKg: weightKg,
        widthM: widthM,
        depthM: depthM,
        dynamicImpactFactor: dynamicImpactFactor,
        includeAllCombosEnvelope: includeAllCombosEnvelope,
        envelopeMemberMaxRatios: envelopeMemberMaxRatios,
        nx: nx,
        ny: ny,
      ),
    );
    if (gen != _safeZoneGen) return null;
    return res;
  }

  /// Offloads iterative KDS 41 VE Section Optimizer to a background Isolate.
  static Future<VeOptimizationResult> optimizeSectionsVeAsync({
    required BuildingConfig config,
    required SimulationResult currentResult,
    double targetMaxRatio = 0.85,
    bool allowDownsize = true,
  }) {
    return Isolate.run(
      () => SmartAutoFixer.optimizeSectionsVE(
        config: config,
        currentResult: currentResult,
        targetMaxRatio: targetMaxRatio,
        allowDownsize: allowDownsize,
      ),
    );
  }

  /// Offloads all 5 analytical & KDS V&V benchmarks to a background Isolate.
  static Future<VvCertificateReport> runVvBenchmarksAsync() {
    return Isolate.run(() => VvBenchmarkSuite.runAll());
  }

  /// Offloads 5-file Structural Engineer Hand-off `.zip` generation to a background Isolate.
  static Future<Uint8List> buildEngineerPackageZipAsync({
    required SimulationResult result,
    required List<ObjectThresholdAssessment> objectAssessments,
    required PlainLanguageReport plainReport,
    PlateSlabFemResult? plateResult,
    ModalVibrationResult? modalResult,
    EnvelopeAnalysisResult? envelopeResult,
    MovingPathAnalysisResult? movingPathResult,
    List<SlabOpening> openings = const [],
  }) {
    final lang = AppL10n.lang;
    return Isolate.run(() {
      AppL10n.setLang(lang);
      return EngineerHandoffPackager.buildPackageZip(
        result: result,
        objectAssessments: objectAssessments,
        plainReport: plainReport,
        plateResult: plateResult,
        modalResult: modalResult,
        envelopeResult: envelopeResult,
        movingPathResult: movingPathResult,
        openings: openings,
      );
    });
  }
}
