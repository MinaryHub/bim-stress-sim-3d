import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';

/// Translates complex KDS 41 / ACI / AISC FEM structural calculations into crystal-clear,
/// everyday English or Korean explanations with real-world analogies for non-experts.
class PlainLanguageExplainer {
  static PlainLanguageReport explain({
    required SimulationResult result,
    required List<ObjectThresholdAssessment> objectAssessments,
    PlateSlabFemResult? plateResult,
    ModalVibrationResult? modalResult,
    EnvelopeAnalysisResult? envelopeResult,
    MovingPathAnalysisResult? movingPathResult,
    List<ObjectClearanceWarning> clearanceWarnings = const [],
  }) {
    final primaryObj =
        objectAssessments.isNotEmpty ? objectAssessments.first : null;

    // Effective worst utilization ratio across building, placed objects, envelope, and plate
    final buildingRatio = envelopeResult?.worstCodeRatio ?? result.maxCodeRatio;
    final objectRatio = primaryObj?.governingRatio ?? 0.0;
    final worstRatio = math.max(buildingRatio, objectRatio);
    final defMm = math.max(
      result.maxDeflectionMm,
      plateResult?.maxDeflectionMm ?? 0.0,
    );
    final allowDefMm = plateResult?.allowableDeflectionMm ??
        (math.max(
              result.config.spansX.reduce(math.max),
              result.config.spansY.reduce(math.max),
            ) *
            1000.0 /
            240.0);

    // 1. Compute intuitive 0..100 safety score
    int score = (100.0 - worstRatio * 55.0).round();
    if (worstRatio > 1.0) {
      score = (40.0 - (worstRatio - 1.0) * 60.0).round();
    } else if (worstRatio > 0.85) {
      score = math.min(score, 68);
    }
    if (modalResult != null && modalResult.isResonanceRisk) score -= 12;
    if (movingPathResult != null && !movingPathResult.isEntirePathSafe) {
      score -= 10;
    }
    if (clearanceWarnings.any((w) => w.isOverlapping)) score -= 8;
    score = score.clamp(5, 99);

    final overallGrade = worstRatio > 1.0 ||
            (movingPathResult != null && !movingPathResult.isEntirePathSafe)
        ? SimpleSafetyGrade.danger
        : (worstRatio > 0.82 ||
                (modalResult != null && modalResult.isResonanceRisk) ||
                clearanceWarnings.isNotEmpty)
            ? SimpleSafetyGrade.caution
            : SimpleSafetyGrade.safe;

    // 2. Headline & 1-minute plain summary
    final String headline;
    final String summary;
    final pctUsed = (worstRatio * 100.0).toStringAsFixed(0);
    final marginPct = math.max(0.0, (1.0 - worstRatio) * 100.0).toStringAsFixed(0);

    if (primaryObj != null) {
      final obj = primaryObj.object;
      final allowKgStr = primaryObj.allowableMaxWeightKg.toStringAsFixed(0);
      final wtKgStr = obj.weightKg.toStringAsFixed(0);
      if (overallGrade == SimpleSafetyGrade.safe) {
        headline = tr(
          'Safe to place "${obj.name}" (${wtKgStr}kg) on ${obj.floor}F ($marginPct% margin)',
          '${obj.floor}층에 "${obj.name}"(${wtKgStr}kg)를 올려도 안전합니다 (여유 $marginPct%)',
        );
        summary = tr(
          'Only $pctUsed% of the slab & column capacity is used. '
          'Think of it like ${(worstRatio * 10).toStringAsFixed(1)} people in a 10-person elevator — plenty of reserve. '
          'This spot can safely support up to ~${allowKgStr}kg.',
          '현재 건물 바닥과 기둥이 버틸 수 있는 전체 힘의 $pctUsed%만 사용됩니다. '
          '비유하자면 엘리베이터 정원 10명 중 ${(worstRatio * 10).toStringAsFixed(1)}명이 탄 정도로 여유가 충분하며, '
          '이 위치에서는 최대 약 ${allowKgStr}kg까지 안전하게 올릴 수 있습니다.',
        );
      } else if (overallGrade == SimpleSafetyGrade.caution) {
        headline = tr(
          '${obj.floor}F "${obj.name}" (${wtKgStr}kg) is feasible but near the limit ($pctUsed%)',
          '${obj.floor}층 "${obj.name}"(${wtKgStr}kg) 설치 가능하나 한계에 가깝습니다 ($pctUsed%)',
        );
        summary = tr(
          'Not in immediate collapse risk, but close to the slab/beam limit ($pctUsed%). '
          'Add a steel load-spreader plate underneath or shift closer to a column for much higher safety '
          '(max allowable here: ~${allowKgStr}kg).',
          '당장 무너지지는 않지만 건물 바닥·보의 허용 한계($pctUsed%)에 근접했습니다. '
          '장비 밑에 두꺼운 철판(하중분산판)을 깔거나 가까운 기둥 옆으로 조금 옮기면 훨씬 튼튼해집니다 '
          '(현재 위치 최대 허용 중량 약 ${allowKgStr}kg).',
        );
      } else {
        headline = tr(
          'Warning: ${obj.floor}F "${obj.name}" (${wtKgStr}kg) exceeds the safe limit ($pctUsed%)',
          '경고: ${obj.floor}층 "${obj.name}"(${wtKgStr}kg)는 현재 위치에서 한계를 넘습니다 ($pctUsed%)',
        );
        summary = tr(
          'Load exceeds 100% structural capacity, risking slab cracking, sagging, or punching shear. '
          'Safe limit at this location is ~${allowKgStr}kg. '
          'Move near a column, install a spreader plate, or upgrade the beam section before installation.',
          '건물이 버틸 수 있는 기준(100%)을 초과해 바닥 균열이나 처짐·뚫림 위험이 큽니다. '
          '이 위치의 안전 한계는 약 ${allowKgStr}kg입니다. '
          '아래 [추천 해결 방법]대로 기둥 옆으로 이동하거나 하중분산판·보 단면 보강 후 설치해야 합니다.',
        );
      }
    } else {
      if (overallGrade == SimpleSafetyGrade.safe) {
        headline = tr(
          'Building structure is overall safe ($pctUsed% capacity used)',
          '현재 건물 구조는 전반적으로 안전합니다 (힘 사용률 $pctUsed%)',
        );
        summary = tr(
          'Columns, beams, and slabs comfortably support the design loads ($marginPct% margin left). '
          'Open the [Objects·Plan] tab to place heavy equipment on any floor and test its safety threshold.',
          '건물의 기둥·보·바닥이 설계 하중을 여유 있게(남은 여유 $marginPct%) 지지하고 있습니다. '
          '특정 층에 무거운 장비나 물건을 올려보고 싶다면 [사물·도면] 탭에서 무게와 크기를 넣어 바로 진단해보세요.',
        );
      } else if (overallGrade == SimpleSafetyGrade.caution) {
        headline = tr(
          'Some structural members are approaching their limit (max $pctUsed%)',
          '건물 일부 부재가 허용 한계에 가깝습니다 (최대 $pctUsed%)',
        );
        summary = tr(
          'Certain beams or columns have reached $pctUsed% utilization. '
          'Before adding heavy equipment, strengthen the highlighted members or place loads close to columns.',
          '일부 보나 기둥의 힘 사용량이 $pctUsed%에 도달했습니다. '
          '추가로 무거운 장비를 올리기 전에 가장 붉게 표시된 부재를 보강하거나 기둥 근처에 배치하는 것이 좋습니다.',
        );
      } else {
        headline = tr(
          'Caution: Some columns/beams exceed the 100% safety limit ($pctUsed%)',
          '주의: 건물 일부 기둥/보가 안전 기준(100%)을 초과했습니다 ($pctUsed%)',
        );
        summary = tr(
          'Members highlighted in red exceed allowable capacity under current loads. '
          'Tap any red member to apply [Upgrade Section +1 Step] or reduce the floor load.',
          '현재 하중 조건에서 붉은색으로 표시된 부재가 버틸 수 있는 한계를 넘었습니다. '
          '붉은 부재를 터치해 [단면 1단계 보강]을 적용하거나 바닥 하중을 줄여주세요.',
        );
      }
    }

    // 3. Plain-language metric cards with everyday analogies
    final cards = <PlainLanguageMetricCard>[];

    // Card 1: Overall structural capacity usage
    cards.add(
      PlainLanguageMetricCard(
        simpleTitle: tr('Column & Beam Load Usage', '기둥·보 힘 사용량'),
        technicalTerm: tr(
          'KDS 41 Strength Ratio (${buildingRatio.toStringAsFixed(2)})',
          'KDS 41 강도 검토비 (${buildingRatio.toStringAsFixed(2)})',
        ),
        simpleValue: tr(
          '${(buildingRatio * 100).toStringAsFixed(0)}% used',
          '${(buildingRatio * 100).toStringAsFixed(0)}% 사용',
        ),
        everydayAnalogy: tr(
          'Over 100% is unsafe. Similar to ${(buildingRatio * 10).clamp(0.1, 15.0).toStringAsFixed(1)} riders inside a 10-person elevator.',
          '100%가 넘으면 위험합니다. 엘리베이터 정원 10명 중 ${(buildingRatio * 10).clamp(0.1, 15.0).toStringAsFixed(1)}명이 탄 상태와 비슷합니다.',
        ),
        grade: _gradeFromRatio(buildingRatio),
        meterPercent: buildingRatio * 100.0,
      ),
    );

    // Card 2: Punching shear (floor puncture) if object placed
    if (primaryObj != null) {
      final pRatio = primaryObj.punchingShearRatio;
      cards.add(
        PlainLanguageMetricCard(
          simpleTitle: tr('Floor Punch-Through Risk', '바닥 뚫림 위험도'),
          technicalTerm: tr(
            'Punching Shear Vu/φVc (${pRatio.toStringAsFixed(2)})',
            '펀칭전단비 Vu/φVc (${pRatio.toStringAsFixed(2)})',
          ),
          simpleValue: '${(pRatio * 100).toStringAsFixed(0)}%',
          everydayAnalogy: tr(
            'Like stepping on a box in high heels vs wide sneakers — placing a wider steel plate under the equipment drastically lowers puncture risk.',
            '하이힐로 종이상자를 밟으면 뚫리지만 넓은 운동화로 밟으면 안전한 것과 같습니다. 장비 밑에 철판을 넓게 깔면 확 줄어듭니다.',
          ),
          grade: _gradeFromRatio(pRatio),
          meterPercent: pRatio * 100.0,
        ),
      );
    }

    // Card 3: Floor sag / deflection
    final defRatio = allowDefMm > 0 ? defMm / allowDefMm : 0.0;
    final coinCount = math.max(1, (defMm / 1.8).round());
    cards.add(
      PlainLanguageMetricCard(
        simpleTitle: tr('Floor Sag / Deflection', '바닥 휘어짐 정도'),
        technicalTerm: tr(
          'Max Deflection δ=${defMm.toStringAsFixed(1)}mm (Limit ${allowDefMm.toStringAsFixed(1)}mm)',
          '최대 처짐 δ=${defMm.toStringAsFixed(1)}mm (허용 ${allowDefMm.toStringAsFixed(1)}mm)',
        ),
        simpleValue: tr(
          '~${(defMm / 10.0).toStringAsFixed(2)} cm sag',
          '약 ${(defMm / 10.0).toStringAsFixed(2)} cm 처짐',
        ),
        everydayAnalogy: tr(
          'About the thickness of $coinCount stacked coins (allowable limit: within ~${(allowDefMm / 10.0).toStringAsFixed(1)} cm).',
          '500원 동전 약 $coinCount개 두께만큼 살짝 휘어지는 수준입니다 (허용 한계: 약 ${(allowDefMm / 10.0).toStringAsFixed(1)}cm 이내).',
        ),
        grade: _gradeFromRatio(defRatio),
        meterPercent: defRatio * 100.0,
      ),
    );

    // Card 4: Floor vibration / resonance
    if (modalResult != null) {
      final vibRatio = modalResult.isResonanceRisk
          ? 1.15
          : (modalResult.walkingPeakAccelPercentG /
              math.max(0.05, modalResult.allowableAccelPercentG));
      cards.add(
        PlainLanguageMetricCard(
          simpleTitle: tr('Floor Vibration & Comfort', '바닥 흔들림·울림 쾌적성'),
          technicalTerm: tr(
            'Natural Freq ${modalResult.floorNaturalFreqHz.toStringAsFixed(1)}Hz · Accel ${modalResult.walkingPeakAccelPercentG.toStringAsFixed(2)}%g',
            '바닥 고유진동수 ${modalResult.floorNaturalFreqHz.toStringAsFixed(1)}Hz · 진동 ${modalResult.walkingPeakAccelPercentG.toStringAsFixed(2)}%g',
          ),
          simpleValue: modalResult.isResonanceRisk
              ? tr('Resonance Risk!', '공진 주의!')
              : modalResult.passesComfortCriterion
                  ? tr('Solid & Comfortable', '흔들림 적음 (쾌적)')
                  : tr('Noticeable Sway', '울림 다소 있음'),
          everydayAnalogy: modalResult.isResonanceRisk
              ? tr(
                  'Like pushing a swing in rhythm — machine RPM matches the floor rhythm, amplifying vibration. Install anti-vibration pads.',
                  '그네를 박자에 맞춰 밀면 크게 흔들리듯, 기계 회전과 바닥 진동이 겹쳐 울릴 수 있습니다. 방진고무를 꼭 까세요.',
                )
              : tr(
                  'Shows how much the floor bounces from footsteps or equipment. Above 5 Hz with low acceleration feels solid and quiet.',
                  '사람이 걷거나 기계가 돌아갈 때 바닥이 얼마나 출렁이는지 보여줍니다. 숫자가 5Hz 이상이고 진동이 낮을수록 묵직하고 안정적입니다.',
                ),
          grade: modalResult.isResonanceRisk
              ? SimpleSafetyGrade.danger
              : modalResult.passesComfortCriterion
                  ? SimpleSafetyGrade.safe
                  : SimpleSafetyGrade.caution,
          meterPercent: vibRatio * 100.0,
        ),
      );
    }

    // Card 5: Moving path safety if analyzed
    if (movingPathResult != null) {
      final pathRatio = movingPathResult.criticalStep.thresholdPercent / 100.0;
      cards.add(
        PlainLanguageMetricCard(
          simpleTitle: tr('Equipment Rigging Path Safety', '장비 옮기는 길 안전도'),
          technicalTerm: tr(
            'Moving Path ${movingPathResult.totalPathLengthM.toStringAsFixed(1)}m (Peak ${movingPathResult.criticalStep.thresholdPercent.toStringAsFixed(0)}%)',
            '이동하중 경로 ${movingPathResult.totalPathLengthM.toStringAsFixed(1)}m (최대 ${movingPathResult.criticalStep.thresholdPercent.toStringAsFixed(0)}%)',
          ),
          simpleValue: movingPathResult.isEntirePathSafe
              ? tr('All Segments Safe', '전 구간 통과 가능')
              : tr('Unsafe Zone on Path', '이동 중 위험 구간 있음'),
          everydayAnalogy: tr(
            'Even if the final spot is safe, rolling heavy equipment across a weak mid-span zone along the way can damage the floor.',
            '장비를 놓을 자리가 안전해도, 옮기는 길 중간(기둥 사이 한가운데 바닥)이 약하면 이동 중 바닥이 손상될 수 있습니다.',
          ),
          grade: _gradeFromRatio(pathRatio),
          meterPercent: pathRatio * 100.0,
        ),
      );
    }

    // 4. Concrete easy action steps
    final actions = <String>[];
    if (primaryObj != null) {
      if (primaryObj.governingRatio > 0.80) {
        actions.add(
          tr(
            '① Easiest Fix: Shift the equipment from mid-span closer to a nearby column to sharply reduce slab deflection and stress.',
            '① 가장 쉬운 해결책: 장비를 바닥 한가운데에서 가까운 기둥 옆으로 옮기면 바닥 휘어짐과 부담이 크게 줄어듭니다.',
          ),
        );
        actions.add(
          tr(
            '② Floor Protection: Place a steel spreader plate (+60 cm wider on each side) under the equipment to cut punching shear.',
            '② 바닥 보호 팁: 장비 아래에 가로·세로 +60cm 더 넓은 강판(하중분산판)을 깔면 바닥 뚫림 위험이 확 내려갑니다.',
          ),
        );
      } else {
        actions.add(
          tr(
            '① Ready to install at this position with comfortable structural margin (max allowable ~${primaryObj.allowableMaxWeightKg.toStringAsFixed(0)}kg).',
            '① 현재 위치에 바로 설치하셔도 구조적으로 여유가 충분합니다 (최대 약 ${primaryObj.allowableMaxWeightKg.toStringAsFixed(0)}kg까지 가능).',
          ),
        );
      }
      if (primaryObj.object.floor > 1) {
        actions.add(
          tr(
            '③ For ultra-heavy machinery, locating on the 1st floor (slab-on-grade) or densely columned bays is always safest.',
            '③ 무게가 아주 큰 장비라면 가급적 1층(또는 지반 지지층)이나 기둥이 촘촘한 구역에 두는 것이 가장 안전합니다.',
          ),
        );
      }
    } else {
      actions.add(
        tr(
          '① Open the [Objects·Plan] tab to enter equipment weight (kg) and footprint dimensions on any floor.',
          '① [사물·도면] 탭에서 올리고 싶은 물건의 무게(kg)와 가로·세로 크기를 입력해보세요.',
        ),
      );
      actions.add(
        tr(
          '② In the 3D view: Blue/Green = Safe, Yellow/Amber = Caution, Red = Reinforcement Needed.',
          '② 3D 화면에서 파란색·초록색은 안전, 노란색은 주의, 빨간색은 보강이 필요한 부분입니다.',
        ),
      );
    }
    if (plateResult != null && plateResult.openingCount > 0) {
      actions.add(
        tr(
          '④ Keep heavy loads at least 1.5 m away from stairwell/elevator slab openings where stress concentrates.',
          '④ 계단실·개구부(바닥 구멍) 모서리는 힘이 몰리므로 무거운 물건은 개구부에서 최소 1.5m 이상 띄워 놓으세요.',
        ),
      );
    }
    if (clearanceWarnings.isNotEmpty) {
      actions.add(
        tr(
          '⑤ Space heavy objects at least 0.6 m apart so their floor stress zones do not overlap.',
          '⑤ 장비끼리 너무 가까이 붙이면 하중이 겹쳐 위험하므로 최소 0.6m 이상 간격을 띄우세요.',
        ),
      );
    }

    // 5. Built-in Non-Expert Glossary
    final glossary = <({String term, String plainMeaning})>[
      (
        term: tr('Threshold (100% / Code Ratio 1.0)', '임계치 (100% / 검토비 1.0)'),
        plainMeaning: tr(
          'Maximum safe capacity line. Under 85% is comfortable; above 100% requires strengthening.',
          '건물이 안전하게 버틸 수 있는 최대 한계선입니다. 85% 이하면 안심, 100%를 넘으면 보강이 필요합니다.',
        ),
      ),
      (
        term: tr('Punching Shear', '펀칭 전단 (Punching Shear)'),
        plainMeaning: tr(
          'Concentrated force trying to punch through a concrete slab under a small heavy base. Widening the base reduces it.',
          '좁은 면적에 무거운 물건이 눌려 바닥 콘크리트가 뚫리려는 힘입니다. 밑판을 넓히면 줄어듭니다.',
        ),
      ),
      (
        term: tr('Deflection (mm)', '처짐 (Deflection, mm)'),
        plainMeaning: tr(
          'How far a floor slab or beam sags downward under weight.',
          '무게 때문에 바닥이나 보가 아래로 살짝 휘어 내려오는 거리입니다.',
        ),
      ),
      (
        term: tr('Column vs Beam vs Slab', '기둥(Column) vs 보(Beam) vs 슬래브(Slab)'),
        plainMeaning: tr(
          'Slab is the floor plate you walk on, beams hold up the slab horizontally, and columns carry all weight down to the ground.',
          '슬래브는 밟고 서는 바닥판, 보는 바닥을 받치는 가로 대들보, 기둥은 모든 무게를 땅으로 내리는 세로 버팀목입니다.',
        ),
      ),
      (
        term: tr('Natural Frequency (Hz) & Resonance', '고유진동수 (Hz) & 공진'),
        plainMeaning: tr(
          'The natural bounce rhythm of a floor. If machine vibration matches it (resonance), shaking multiplies.',
          '바닥이 흔들리기 쉬운 박자입니다. 기계 진동 박자와 겹치면(공진) 바닥이 크게 울립니다.',
        ),
      ),
      (
        term: tr('Load Envelope (LC1~LC7)', '하중조합 포락 (Envelope)'),
        plainMeaning: tr(
          'Tests 7 scenarios (service, max live, seismic, wind) and picks the single worst-case result for safety.',
          '평상시·최대 적재·지진·강풍 등 7가지 상황을 모두 시험해 그중 가장 불리한 최악의 결과를 골라낸 안전 검토입니다.',
        ),
      ),
    ];

    return PlainLanguageReport(
      safetyScore: score,
      overallGrade: overallGrade,
      headline: headline,
      oneMinuteSummary: summary,
      metricCards: cards,
      easyActionSteps: actions,
      glossary: glossary,
    );
  }

  static SimpleSafetyGrade _gradeFromRatio(double r) {
    if (r > 1.0) return SimpleSafetyGrade.danger;
    if (r > 0.82) return SimpleSafetyGrade.caution;
    return SimpleSafetyGrade.safe;
  }
}
