import 'dart:math' as math;
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'rust_ffi_solver.dart';

/// Modal Eigenvalue (Rust FFI + Dart fallback) & AISC Design Guide 11 / KDS 41
/// Floor Vibration and Rotating Equipment Resonance Analyzer.
class ModalVibrationAnalyzer {
  static ModalVibrationResult analyze({
    required BuildingConfig config,
    required PlateSlabFemResult plateResult,
    double equipmentOperatingRpm = 0.0,
  }) {
    final stories = config.stories.clamp(1, 40);
    final nCols = config.gridX.length * config.gridY.length;
    final eKpa = config.material.elasticModulusMPa * 1000.0;
    final colI = config.columnSection.iyM4;

    // 1. Assemble Story Shear Building Stiffness Matrix K (stories x stories, tridiagonal bw=2)
    // and Lumped Story Mass Matrix M (metric tons = kN·s²/m)
    final storyK = List<double>.filled(stories, 0.0);
    final storyM = List<double>.filled(stories, 0.0);
    final floorArea = config.totalWidthX * config.totalDepthY;
    final slabSelfKNm2 = (config.slabThicknessMm / 1000.0) * 24.0;
    final baseMassPerFloorTon =
        (slabSelfKNm2 + config.sdlKNm2 + 0.25 * config.liveLoadKNm2) *
            floorArea /
            9.80665;

    for (int s = 0; s < stories; s++) {
      final h = config.storyHeights[s].clamp(2.5, 10.0);
      // Frame lateral stiffness (12EI/h^3 per column * frame flexibility factor 0.65)
      double kStory = nCols * 12.0 * eKpa * colI / math.pow(h, 3) * 0.65;
      // Add core shear wall lateral stiffness when enabled
      if (config.shearWalls.isNotEmpty) {
        final tWall =
            (config.shearWalls.first.thicknessMm / 1000.0).clamp(0.15, 0.60);
        final lWall = config.spansX.first.clamp(3.0, 12.0);
        final gKpa = eKpa / (2.0 * (1.0 + config.material.poissonRatio));
        final kWallFlex = 3.0 * eKpa * (tWall * math.pow(lWall, 3) / 12.0) / math.pow(h, 3);
        final kWallShear = gKpa * tWall * lWall / (1.2 * h);
        final kWallEff = (kWallFlex * kWallShear) / (kWallFlex + kWallShear);
        kStory += config.shearWalls.length * kWallEff;
      }
      storyK[s] = kStory;

      double extraMassTon = 0.0;
      for (final obj in config.placedObjects) {
        if (obj.floor == s + 1) extraMassTon += obj.weightTon;
      }
      storyM[s] = math.max(10.0, baseMassPerFloorTon + extraMassTon);
    }

    // Build banded upper-triangular K (bw = 2)
    final kBand = Float64List(stories * 2);
    final mDiag = Float64List(stories);
    for (int s = 0; s < stories; s++) {
      final kBelow = storyK[s];
      final kAbove = (s + 1 < stories) ? storyK[s + 1] : 0.0;
      kBand[s * 2] = kBelow + kAbove;
      if (s + 1 < stories) {
        kBand[s * 2 + 1] = -kAbove;
      }
      mDiag[s] = storyM[s];
    }

    final reqModes = math.min(3, stories);
    final rustModal = RustFfiSolver.solveModalBanded(
      Float64List.fromList(kBand),
      mDiag,
      stories,
      2,
      numModes: reqModes,
      maxIter: 80,
    );

    final modes = <ModalModeInfo>[];
    String backend;
    if (rustModal != null && rustModal.frequenciesHz.isNotEmpty) {
      backend = 'Rust FFI Modal Solver';
      for (int m = 0; m < rustModal.frequenciesHz.length; m++) {
        final f = rustModal.frequenciesHz[m].clamp(0.05, 500.0);
        final shape = _normalizeShape(rustModal.modeShapes[m]);
        modes.add(
          ModalModeInfo(
            modeNumber: m + 1,
            frequencyHz: f,
            periodSec: 1.0 / f,
            dominantDirection: m == 0
                ? tr('1st Fundamental Mode (Lateral Sway)', '1차 주진동 모드 (수평 횡진동)')
                : m == 1
                    ? tr('2nd Higher Mode (S-Curve Sway)', '2차 고차 모드 (S자 횡진동)')
                    : tr('3rd Higher Mode (Complex Sway)', '3차 고차 모드 (복합 진동)'),
            normalizedStoryProfile: shape,
          ),
        );
      }
    } else {
      backend = 'Dart Modal Eigenvalue Solver';
      final dartRes = _solveModalDart(kBand, mDiag, stories, reqModes);
      for (int m = 0; m < dartRes.length; m++) {
        final f = dartRes[m].freqHz.clamp(0.05, 500.0);
        modes.add(
          ModalModeInfo(
            modeNumber: m + 1,
            frequencyHz: f,
            periodSec: 1.0 / f,
            dominantDirection: m == 0
                ? tr('1st Fundamental Mode (Lateral Sway)', '1차 주진동 모드 (수평 횡진동)')
                : m == 1
                    ? tr('2nd Higher Mode (S-Curve Sway)', '2차 고차 모드 (S자 횡진동)')
                    : tr('3rd Higher Mode (Complex Sway)', '3차 고차 모드 (복합 진동)'),
            normalizedStoryProfile: dartRes[m].shape,
          ),
        );
      }
    }

    // 2. Floor Vertical Natural Frequency (AISC Design Guide 11 Dunkerley formula: f_n = 18 / sqrt(delta_mm))
    final staticDefMm = math.max(0.25, plateResult.maxDeflectionMm);
    final floorFreqHz = (18.0 / math.sqrt(staticDefMm)).clamp(1.5, 45.0);

    // 3. Walking Vibration Peak Acceleration (AISC DG11 Ch.4: ap/g = P0 * exp(-0.35*fn) / (beta * W))
    const p0WalkingKN = 0.29; // rhythmic walking constant (kN)
    final betaDamping = config.system == StructuralSystem.rc ? 0.035 : 0.025;
    final effectivePanelWeightKN = math.max(
      120.0,
      baseMassPerFloorTon * 9.80665 /
          math.max(1, config.spansX.length * config.spansY.length) *
          1.4,
    );
    final apOverG = (p0WalkingKN * math.exp(-0.35 * floorFreqHz)) /
        (betaDamping * effectivePanelWeightKN);
    final walkingAccelPctG = (apOverG * 100.0).clamp(0.01, 5.0);

    final hasSensitiveEquip = config.placedObjects.any(
      (o) =>
          o.category.contains('의료') ||
          o.category.contains('정밀') ||
          o.category.contains('Medical') ||
          o.category.contains('Precision') ||
          o.name.contains('MRI') ||
          o.name.contains('CT'),
    );
    final allowAccelPctG = hasSensitiveEquip ? 0.25 : 0.50;
    final passesComfort = walkingAccelPctG <= allowAccelPctG && floorFreqHz >= 4.0;

    // 4. Equipment Rotating Frequency Resonance Check (RPM / 60 Hz)
    final equipFreqHz = equipmentOperatingRpm > 0 ? equipmentOperatingRpm / 60.0 : 0.0;
    final resonanceRatio =
        equipFreqHz > 0 ? equipFreqHz / floorFreqHz : 0.0;
    // Resonance risk if forcing frequency or its 2nd harmonic is within ±20% of floor natural freq
    final isResonanceRisk = equipFreqHz > 0 &&
        ((resonanceRatio >= 0.80 && resonanceRatio <= 1.25) ||
            ((resonanceRatio * 2.0) >= 0.85 && (resonanceRatio * 2.0) <= 1.15));

    String plainSummary;
    if (isResonanceRisk) {
      plainSummary = tr(
        'Caution: Equipment forcing freq (${equipFreqHz.toStringAsFixed(1)} Hz) matches floor natural freq (${floorFreqHz.toStringAsFixed(1)} Hz) — resonance risk! Install anti-vibration isolators.',
        '주의: 장비 회전 진동(${equipFreqHz.toStringAsFixed(1)}Hz)이 바닥 고유진동수(${floorFreqHz.toStringAsFixed(1)}Hz)와 겹쳐 공진(울림) 위험이 있습니다. 방진패드(아이솔레이터) 설치를 권장합니다.',
      );
    } else if (!passesComfort) {
      plainSummary = tr(
        'Floor acceleration (${walkingAccelPctG.toStringAsFixed(2)}%g) exceeds limit (${allowAccelPctG.toStringAsFixed(2)}%g); noticeable bounce may occur during walking or operation.',
        '바닥 진동 가속도(${walkingAccelPctG.toStringAsFixed(2)}%g)가 기준(${allowAccelPctG.toStringAsFixed(2)}%g)을 초과해 사람이 걷거나 장비 가동 시 출렁임이 느껴질 수 있습니다.',
      );
    } else {
      plainSummary = tr(
        'Floor natural frequency ${floorFreqHz.toStringAsFixed(1)} Hz and walking accel ${walkingAccelPctG.toStringAsFixed(2)}%g — solid and comfortable floor performance.',
        '바닥 고유진동수 ${floorFreqHz.toStringAsFixed(1)}Hz, 보행 진동 ${walkingAccelPctG.toStringAsFixed(2)}%g로 흔들림 없이 쾌적하고 안정적인 바닥입니다.',
      );
    }

    return ModalVibrationResult(
      buildingModes: modes,
      floorNaturalFreqHz: floorFreqHz,
      equipmentOperatingRpm: equipmentOperatingRpm,
      equipmentFreqHz: equipFreqHz,
      resonanceRatio: resonanceRatio,
      isResonanceRisk: isResonanceRisk,
      walkingPeakAccelPercentG: walkingAccelPctG,
      allowableAccelPercentG: allowAccelPctG,
      passesComfortCriterion: passesComfort,
      solverBackend: backend,
      plainLanguageSummary: plainSummary,
    );
  }

  static List<double> _normalizeShape(List<double> raw) {
    double maxAbs = 0.0;
    for (final v in raw) {
      if (v.abs() > maxAbs) maxAbs = v.abs();
    }
    if (maxAbs < 1e-12) return List<double>.filled(raw.length, 0.0);
    return raw.map((v) => v / maxAbs).toList();
  }

  static List<({double freqHz, List<double> shape})> _solveModalDart(
    Float64List kBand,
    Float64List mDiag,
    int n,
    int numModes,
  ) {
    // Factor tridiagonal SPD (bw=2)
    final u = Float64List.fromList(kBand);
    for (int i = 0; i < n; i++) {
      final pivot = u[i * 2] > 1e-12 ? math.sqrt(u[i * 2]) : 1e-6;
      u[i * 2] = pivot;
      if (i + 1 < n) {
        final u1 = u[i * 2 + 1] / pivot;
        u[i * 2 + 1] = u1;
        u[(i + 1) * 2] -= u1 * u1;
      }
    }

    final results = <({double freqHz, List<double> shape})>[];
    final prevModes = <List<double>>[];

    for (int mode = 0; mode < numModes; mode++) {
      final v = List<double>.generate(
        n,
        (i) => math.sin((mode + 1) * (i + 1) * 1.13 + i * 0.37) + 0.4,
      );
      double lambda = 1.0;

      for (int iter = 0; iter < 60; iter++) {
        // Orthogonalize
        for (final pm in prevModes) {
          double dot = 0.0;
          for (int i = 0; i < n; i++) {
            dot += v[i] * mDiag[i] * pm[i];
          }
          for (int i = 0; i < n; i++) {
            v[i] -= dot * pm[i];
          }
        }
        double normM = 0.0;
        for (int i = 0; i < n; i++) {
          normM += v[i] * mDiag[i] * v[i];
        }
        if (normM <= 1e-24) break;
        final invN = 1.0 / math.sqrt(normM);
        for (int i = 0; i < n; i++) {
          v[i] *= invN;
        }

        // Solve U^T U y = M v
        final y = List<double>.generate(n, (i) => mDiag[i] * v[i]);
        for (int i = 0; i < n; i++) {
          y[i] /= u[i * 2];
          if (i + 1 < n) y[i + 1] -= u[i * 2 + 1] * y[i];
        }
        for (int i = n - 1; i >= 0; i--) {
          double s = y[i];
          if (i + 1 < n) s -= u[i * 2 + 1] * y[i + 1];
          y[i] = s / u[i * 2];
        }

        for (final pm in prevModes) {
          double dot = 0.0;
          for (int i = 0; i < n; i++) {
            dot += y[i] * mDiag[i] * pm[i];
          }
          for (int i = 0; i < n; i++) {
            y[i] -= dot * pm[i];
          }
        }

        double vmy = 0.0;
        double ymy = 0.0;
        for (int i = 0; i < n; i++) {
          vmy += v[i] * mDiag[i] * y[i];
          ymy += y[i] * mDiag[i] * y[i];
        }
        if (ymy <= 1e-24 || vmy.abs() <= 1e-24) break;
        lambda = (1.0 / vmy).clamp(1e-6, 1e9);
        final invY = 1.0 / math.sqrt(ymy);
        for (int i = 0; i < n; i++) {
          v[i] = y[i] * invY;
        }
      }

      prevModes.add(List<double>.from(v));
      results.add((
        freqHz: math.sqrt(lambda) / (2.0 * math.pi),
        shape: _normalizeShape(v),
      ));
    }
    return results;
  }
}
