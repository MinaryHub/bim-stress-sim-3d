import 'package:flutter_test/flutter_test.dart';
import 'package:bim_stress_sim/engine/analysis_pipeline.dart';
import 'package:bim_stress_sim/models/structural_models.dart';

void main() {
  group('BuildingConfig.fromJson sanitising', () {
    test('empty / invalid grids fall back to defaults instead of crashing', () {
      final cfg = BuildingConfig.fromJson({
        'spansX': <dynamic>[],
        'spansY': <dynamic>['abc', -3, 0],
        'storyHeights': null,
        'slabThicknessMm': -50,
      });
      expect(cfg.spansX, isNotEmpty);
      expect(cfg.spansY, isNotEmpty);
      expect(cfg.storyHeights, isNotEmpty);
      expect(cfg.spansX.every((v) => v > 0 && v.isFinite), isTrue);
      expect(cfg.spansY.every((v) => v > 0 && v.isFinite), isTrue);
      expect(cfg.slabThicknessMm, greaterThan(0));
    });

    test('round-trip keeps valid geometry untouched', () {
      final original = BuildingPresets.all.first;
      final restored = BuildingConfig.fromJson(original.toJson());
      expect(restored.spansX, original.spansX);
      expect(restored.spansY, original.spansY);
      expect(restored.storyHeights, original.storyHeights);
      expect(restored.slabThicknessMm, original.slabThicknessMm);
    });
  });

  group('runAnalysisPipeline', () {
    test('produces finite results for every preset', () {
      for (final preset in BuildingPresets.all) {
        final bundle = runAnalysisPipeline(AnalysisRequest(config: preset));
        final r = bundle.result;
        expect(r.members, isNotEmpty, reason: preset.name);
        expect(r.maxCodeRatio.isFinite, isTrue, reason: preset.name);
        expect(r.maxDeflectionMm.isFinite, isTrue, reason: preset.name);
        expect(bundle.pipelineMs, greaterThanOrEqualTo(0));
      }
    });

    test('reuseResult skips the frame solve and returns the same result', () {
      final cfg = BuildingPresets.all.first;
      final first = runAnalysisPipeline(AnalysisRequest(config: cfg));
      final second = runAnalysisPipeline(
        AnalysisRequest(config: cfg, reuseResult: first.result),
      );
      expect(identical(second.result, first.result), isTrue);
    });
  });
}
