import 'dart:isolate';

import '../models/structural_models.dart';
import 'envelope_and_path_analyzer.dart';
import 'plate_slab_fem.dart';
import 'rsa_and_vv_engine.dart';
import 'smart_auto_fixer.dart';

/// Non-blocking background solver pipeline using Dart [Isolate.run] so heavy CAE tasks
/// (LC1~LC7 full envelope, high-resolution Mindlin-Reissner Q4 plate FEM, Floor Safe-Zone
/// Heatmaps, VE section optimization, and V&V benchmarks) never drop frames on the 60 FPS UI thread.
class AsyncSolverPipeline {
  AsyncSolverPipeline._();

  static int _safeZoneGen = 0;
  static int _envelopeGen = 0;

  /// Offloads full LC1~LC7 envelope analysis to a background Isolate with stale-request cancellation.
  /// Returns `null` if a newer request superseded this one while computing.
  static Future<EnvelopeAnalysisResult?> solveAllCombosEnvelopeAsync(
    BuildingConfig config,
  ) async {
    final gen = ++_envelopeGen;
    final res = await Isolate.run(
      () => EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(config),
    );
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
}
