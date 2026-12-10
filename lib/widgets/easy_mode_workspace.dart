import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/smart_auto_fixer.dart';
import '../engine/smart_building_estimator.dart';
import '../models/structural_models.dart';

/// Guided 3-Step Non-Expert Workspace ("Easy Mode"):
/// Runs the exact same Rust FFI FEM + KDS 41 engine underneath, but presents only:
///   1. Building & Real-World Scenario Selection (+ 10-Sec Smart Building Estimator when blueprints are missing)
///   2. Heavy Equipment Placement on an Interactive 2D Floor Safe-Zone Heatmap (Green/Amber/Red)
///   3. Traffic-Light Safety Score (0~100) + 1-Click Auto-Fix Proposals + Structural Engineer .zip Package
class EasyModeWorkspace extends StatefulWidget {
  final BuildingConfig config;
  final SimulationResult result;
  final List<ObjectThresholdAssessment> objectAssessments;
  final PlainLanguageReport plainReport;
  final ValueChanged<BuildingConfig> onConfigChanged;
  final VoidCallback onSwitchToProMode;
  final VoidCallback onExportPdfReport;
  final VoidCallback? onExportEngineerPackage;
  final VoidCallback? onRunAnalysis;
  final VoidCallback? onOpenEngineeringLab;
  final Widget embedded3DViewport;

  const EasyModeWorkspace({
    super.key,
    required this.config,
    required this.result,
    required this.objectAssessments,
    required this.plainReport,
    required this.onConfigChanged,
    required this.onSwitchToProMode,
    required this.onExportPdfReport,
    this.onExportEngineerPackage,
    this.onRunAnalysis,
    this.onOpenEngineeringLab,
    required this.embedded3DViewport,
  });

  @override
  State<EasyModeWorkspace> createState() => _EasyModeWorkspaceState();
}

class _EasyModeWorkspaceState extends State<EasyModeWorkspace> {
  bool _show3DView = false;
  bool _showSmartEstimator = false;
  bool _hasEstimatedBuilding = false;
  BuildingEra _estEra = BuildingEra.kds2016Plus;
  SimpleBuildingUse _estUse = SimpleBuildingUse.office;
  FloorAreaTier _estArea = FloorAreaTier.medium;
  int _estStories = 5;
  bool _includeAllCombosSafeZone = false;

  // Memoized FEM Safe-Zone Map, Auto-Fixes, and Uncertainty Safety Band (Zero-Jank UI frames)
  String? _cachedSignature;
  FloorSafeZoneMap? _cachedSafeMap;
  List<AutoFixProposal>? _cachedFixes;
  UncertaintySafetyBand? _cachedUncertaintyBand;

  PlacedObjectSpec get _activeObject {
    if (widget.config.placedObjects.isNotEmpty) {
      return widget.config.placedObjects.last;
    }
    return PlacedObjectPresets.catalog.first.copyWith(
      floor: math.min(3, widget.config.stories),
      xM: widget.config.totalWidthX * 0.5,
      yM: widget.config.totalDepthY * 0.5,
    );
  }

  void _updateOrAddActiveObject(PlacedObjectSpec next) {
    final list = List<PlacedObjectSpec>.from(widget.config.placedObjects);
    final idx = list.indexWhere((o) => o.id == next.id);
    if (idx >= 0) {
      list[idx] = next;
    } else {
      list.add(next);
    }
    widget.onConfigChanged(widget.config.copyWith(placedObjects: list));
  }

  void _applyScenario({
    required BuildingConfig baseBuilding,
    required PlacedObjectSpec presetObj,
    required int floor,
  }) {
    final f = floor.clamp(1, baseBuilding.stories);
    final placed = presetObj.copyWith(
      id: 'EASY-${DateTime.now().millisecondsSinceEpoch % 10000}',
      floor: f,
      xM: double.parse((baseBuilding.totalWidthX * 0.5).toStringAsFixed(2)),
      yM: double.parse((baseBuilding.totalDepthY * 0.5).toStringAsFixed(2)),
    );
    widget.onConfigChanged(baseBuilding.copyWith(placedObjects: [placed]));
  }

  void _applySmartEstimatedBuilding() {
    final estimated = SmartBuildingEstimator.estimateBuilding(
      era: _estEra,
      use: _estUse,
      areaTier: _estArea,
      stories: _estStories,
    );
    final adaptedObjs = widget.config.placedObjects.map((o) {
      return o.copyWith(
        floor: o.floor.clamp(1, estimated.stories),
        xM: double.parse(
          o.xM
              .clamp(o.widthM * 0.5, math.max(o.widthM * 0.5, estimated.totalWidthX - o.widthM * 0.5))
              .toStringAsFixed(2),
        ),
        yM: double.parse(
          o.yM
              .clamp(o.depthM * 0.5, math.max(o.depthM * 0.5, estimated.totalDepthY - o.depthM * 0.5))
              .toStringAsFixed(2),
        ),
      );
    }).toList();
    setState(() => _hasEstimatedBuilding = true);
    widget.onConfigChanged(estimated.copyWith(placedObjects: adaptedObjs));
  }

  void _ensureMemoized(PlacedObjectSpec obj) {
    final sig = '${jsonEncode(widget.config.toJson())}|${AppL10n.lang.name}|'
        '${obj.floor}|${obj.weightKg.toStringAsFixed(1)}|${obj.widthM.toStringAsFixed(2)}|'
        '${obj.depthM.toStringAsFixed(2)}|${obj.dynamicImpactFactor.toStringAsFixed(2)}|'
        '$_includeAllCombosSafeZone|$_showSmartEstimator|$_hasEstimatedBuilding';
    if (_cachedSignature == sig &&
        _cachedSafeMap != null &&
        _cachedFixes != null) {
      return;
    }
    final safeMap = SmartAutoFixer.computeFloorSafeZoneMap(
      config: widget.config,
      baseResult: widget.result,
      floor: obj.floor,
      weightKg: obj.weightKg,
      widthM: obj.widthM,
      depthM: obj.depthM,
      dynamicImpactFactor: obj.dynamicImpactFactor,
      includeAllCombosEnvelope: _includeAllCombosSafeZone,
      nx: 12,
      ny: 10,
    );
    final autoFixes = SmartAutoFixer.generateEasyFixes(
      config: widget.config,
      currentResult: widget.result,
      assessments: widget.objectAssessments,
      currentPlainReport: widget.plainReport,
      safeZoneMap: safeMap,
    );
    final band = (_showSmartEstimator || _hasEstimatedBuilding)
        ? SmartBuildingEstimator.evaluateUncertaintyBand(
            widget.config,
            widget.result,
            widget.plainReport,
          )
        : null;

    _cachedSignature = sig;
    _cachedSafeMap = safeMap;
    _cachedFixes = autoFixes;
    _cachedUncertaintyBand = band;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 960;
    final obj = _activeObject;
    final hasPlacedObject = widget.config.placedObjects.isNotEmpty;

    _ensureMemoized(obj);
    final safeMap = _cachedSafeMap!;
    final autoFixes = _cachedFixes!;

    if (isWide) {
      return Row(
        children: [
          SizedBox(
            width: 440,
            child: Container(
              decoration: const BoxDecoration(
                color: Color(0xFF0C1322),
                border: Border(right: BorderSide(color: Color(0xFF1E2D4A))),
              ),
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  _buildHeaderBanner(),
                  const SizedBox(height: 12),
                  _buildStep1BuildingCard(),
                  const SizedBox(height: 12),
                  _buildStep2ObjectControls(obj, hasPlacedObject),
                  const SizedBox(height: 12),
                  _buildStep3AutoFixCard(autoFixes),
                  const SizedBox(height: 12),
                  _buildDisclaimerCard(),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                _buildRightPaneTopBar(safeMap),
                Expanded(
                  child: _show3DView
                      ? widget.embedded3DViewport
                      : _buildInteractiveSafeZonePanel(
                          safeMap: safeMap,
                          activeObj: obj,
                          hasPlacedObject: hasPlacedObject,
                        ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    // Mobile / Tablet compact guided 3-step vertical flow
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _buildHeaderBanner(),
        const SizedBox(height: 10),
        _buildVerdictScoreHero(),
        const SizedBox(height: 10),
        _buildStep1BuildingCard(),
        const SizedBox(height: 10),
        _buildStep2ObjectControls(obj, hasPlacedObject),
        const SizedBox(height: 10),
        _buildRightPaneTopBar(safeMap),
        SizedBox(
          height: 310,
          child: _show3DView
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: widget.embedded3DViewport,
                )
              : _buildInteractiveSafeZonePanel(
                  safeMap: safeMap,
                  activeObj: obj,
                  hasPlacedObject: hasPlacedObject,
                ),
        ),
        const SizedBox(height: 10),
        _buildStep3AutoFixCard(autoFixes),
        const SizedBox(height: 10),
        _buildDisclaimerCard(),
      ],
    );
  }

  Widget _buildHeaderBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0E293B), Color(0xFF13223D)],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF34D399).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: Color(0xFF34D399),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Easy Guided Mode (Pro FEM Engine)', '비전문가 간편 모드 (전문 FEM 엔진 구동)'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr(
                    'Pick a building, tap a green floor zone to place equipment, and apply 1-click fixes.',
                    '건물을 고르고 바닥의 초록 안전 구역에 물건을 놓으면, 원클릭 해결책까지 자동 제안합니다.',
                  ),
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerdictScoreHero() {
    final r = widget.plainReport;
    final accent = switch (r.overallGrade) {
      SimpleSafetyGrade.safe => const Color(0xFF10B981),
      SimpleSafetyGrade.caution => const Color(0xFFF59E0B),
      SimpleSafetyGrade.danger => const Color(0xFFEF4444),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111B2E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.65), width: 1.3),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.18),
              border: Border.all(color: accent, width: 2.2),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${r.safetyScore}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
                Text(
                  tr('pts', '점'),
                  style: TextStyle(
                    color: accent.withValues(alpha: 0.85),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.overallGrade.badge,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  r.headline,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  r.oneMinuteSummary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1BuildingCard() {
    final presets = BuildingPresets.all;
    final objCatalog = PlacedObjectPresets.catalog;
    final band = _cachedUncertaintyBand;

    return _stepCard(
      stepNumber: '1',
      title: tr('Choose Building or Quick Scenario', '건물 유형 또는 빠른 시나리오 선택'),
      color: const Color(0xFF38BDF8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: presets.map((p) {
              final selected = p.name == widget.config.name;
              return ChoiceChip(
                label: Text(p.name, style: const TextStyle(fontSize: 11)),
                selected: selected,
                selectedColor: const Color(0xFF38BDF8),
                labelStyle: TextStyle(
                  color: selected ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) {
                  setState(() => _hasEstimatedBuilding = false);
                  widget.onConfigChanged(p);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('toggleSmartEstimatorButton'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                backgroundColor: _showSmartEstimator
                    ? const Color(0xFF0EA5E9).withValues(alpha: 0.16)
                    : const Color(0xFF13203A),
                side: BorderSide(
                  color: _showSmartEstimator
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF28426B),
                ),
                foregroundColor: const Color(0xFF7DD3FC),
              ),
              onPressed: () =>
                  setState(() => _showSmartEstimator = !_showSmartEstimator),
              icon: Icon(
                _showSmartEstimator
                    ? Icons.expand_less_rounded
                    : Icons.auto_fix_normal_rounded,
                size: 15,
              ),
              label: Text(
                tr(
                  'No Blueprint? 10-Sec Smart Building Estimator',
                  '도면이 없나요? 10초 건물 자동 추정기',
                ),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (_showSmartEstimator) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1426),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF26406B)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'Select construction era, usage & floor size — KBC/KDS structural specs are inferred automatically:',
                      '준공연도·용도·면적만 고르면 해당 시기 한국 건축구조기준(KBC/KDS) 부재를 자동 역산합니다:',
                    ),
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: BuildingEra.values.map((era) {
                      final sel = _estEra == era;
                      return ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(era.label, style: const TextStyle(fontSize: 10)),
                        selected: sel,
                        selectedColor: const Color(0xFF38BDF8),
                        labelStyle: TextStyle(
                          color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                        ),
                        onSelected: (_) => setState(() => _estEra = era),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: SimpleBuildingUse.values.map((u) {
                      final sel = _estUse == u;
                      return ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(u.label, style: const TextStyle(fontSize: 10)),
                        selected: sel,
                        selectedColor: const Color(0xFF34D399),
                        labelStyle: TextStyle(
                          color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                        ),
                        onSelected: (_) => setState(() => _estUse = u),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: FloorAreaTier.values.map((tier) {
                      final sel = _estArea == tier;
                      return ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(tier.label, style: const TextStyle(fontSize: 10)),
                        selected: sel,
                        selectedColor: const Color(0xFFA78BFA),
                        labelStyle: TextStyle(
                          color: sel ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                        ),
                        onSelected: (_) => setState(() => _estArea = tier),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  _simpleSlider(
                    label: tr('Building Total Stories', '건물 지상 층수'),
                    valueText: '${_estStories}F',
                    value: _estStories.toDouble(),
                    min: 1,
                    max: 8,
                    divisions: 7,
                    onChanged: (v) => setState(() => _estStories = v.round()),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('applySmartEstimatorButton'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: const Color(0xFF0EA5E9),
                      ),
                      onPressed: _applySmartEstimatedBuilding,
                      icon: const Icon(Icons.bolt_rounded, size: 15),
                      label: Text(
                        tr(
                          'Apply Inferred Building Model',
                          '추정 건물 구조모델 즉시 적용',
                        ),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (band != null) ...[
            const SizedBox(height: 8),
            Container(
              key: const Key('uncertaintySafetyBandCard'),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: (band.isEvenConservativeSafe
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B))
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: (band.isEvenConservativeSafe
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B))
                      .withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        band.isEvenConservativeSafe
                            ? Icons.shield_rounded
                            : Icons.warning_amber_rounded,
                        size: 14,
                        color: band.isEvenConservativeSafe
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFBBF24),
                      ),
                      Text(
                        tr(
                          'Uncertainty Band: Standard ${band.standardScore} pts ↔ Conservative ${band.conservativeScore} pts',
                          '불확실성 안전범위: 표준 ${band.standardScore}점 ↔ 보수적 하한 ${band.conservativeScore}점',
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    band.summaryText,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 10.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            tr('1-Tap Real-World Scenarios:', '원클릭 현장 시나리오:'),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ActionChip(
                avatar: const Icon(Icons.local_hospital_outlined, size: 14, color: Color(0xFF34D399)),
                label: Text(
                  tr('5F Office · 3F MRI 4.5t', '5층 오피스 · 3층 MRI 4.5톤'),
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                ),
                backgroundColor: const Color(0xFF15233D),
                side: const BorderSide(color: Color(0xFF283D63)),
                onPressed: () => _applyScenario(
                  baseBuilding: BuildingPresets.rcOffice5F,
                  presetObj: objCatalog[0],
                  floor: 3,
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.precision_manufacturing_outlined, size: 14, color: Color(0xFFF59E0B)),
                label: Text(
                  tr('Factory · 2F Press 9.5t', '공장동 · 2층 사출성형기 9.5톤'),
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                ),
                backgroundColor: const Color(0xFF15233D),
                side: const BorderSide(color: Color(0xFF283D63)),
                onPressed: () => _applyScenario(
                  baseBuilding: BuildingPresets.steelCommercial4F,
                  presetObj: objCatalog[4],
                  floor: 2,
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.dns_outlined, size: 14, color: Color(0xFF38BDF8)),
                label: Text(
                  tr('Office · 3F Server 3.8t', '오피스 · 3층 서버랙 3.8톤'),
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                ),
                backgroundColor: const Color(0xFF15233D),
                side: const BorderSide(color: Color(0xFF283D63)),
                onPressed: () => _applyScenario(
                  baseBuilding: BuildingPresets.rcOffice5F,
                  presetObj: objCatalog[1],
                  floor: 3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStep2ObjectControls(PlacedObjectSpec obj, bool hasPlacedObject) {
    final impactChoices = <(double, String)>[
      (1.0, tr('Static 1.0×', '정적 1.0×')),
      (1.25, tr('Rotating/Vib 1.25×', '회전·진동 1.25×')),
      (1.35, tr('Forklift/Move 1.35×', '지게차·주행 1.35×')),
    ];

    return _stepCard(
      stepNumber: '2',
      title: tr('Equipment Weight, Size & Floor', '배치할 사물·장비 무게 · 크기 · 층'),
      color: const Color(0xFFA78BFA),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: PlacedObjectPresets.catalog.take(5).map((preset) {
              return OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: const BorderSide(color: Color(0xFF334155)),
                  foregroundColor: const Color(0xFFE2E8F0),
                ),
                onPressed: () {
                  _updateOrAddActiveObject(
                    preset.copyWith(
                      id: hasPlacedObject ? obj.id : 'EASY-OBJ-1',
                      floor: obj.floor.clamp(1, widget.config.stories),
                      xM: obj.xM,
                      yM: obj.yM,
                    ),
                  );
                },
                child: Text(
                  '${preset.name} (${preset.weightTon.toStringAsFixed(1)}t)',
                  style: const TextStyle(fontSize: 10.5),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Multi-Equipment Room Arrays:', '다중 장비 군집 배치 프리셋:'),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: EquipmentArrayPreset.values.map((arr) {
              return ActionChip(
                key: Key('equipArray_${arr.name}'),
                visualDensity: VisualDensity.compact,
                avatar: const Icon(
                  Icons.grid_view_rounded,
                  size: 13,
                  color: Color(0xFFA78BFA),
                ),
                label: Text(
                  arr.label,
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                ),
                backgroundColor: const Color(0xFF171F36),
                side: const BorderSide(color: Color(0xFF313F66)),
                onPressed: () {
                  final objs = SmartBuildingEstimator.generateEquipmentArray(
                    config: widget.config,
                    preset: arr,
                    floor: obj.floor,
                  );
                  widget.onConfigChanged(
                    widget.config.copyWith(placedObjects: objs),
                  );
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Dynamic Impact Factor (Effective ${(obj.effectiveWeightKg / 1000.0).toStringAsFixed(2)} t):',
              '동적 충격·진동 할증계수 (유효하중 ${(obj.effectiveWeightKg / 1000.0).toStringAsFixed(2)}톤):',
            ),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: impactChoices.map((choice) {
              final selected = (obj.dynamicImpactFactor - choice.$1).abs() < 0.03;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(choice.$2, style: const TextStyle(fontSize: 10.5)),
                selected: selected,
                selectedColor: const Color(0xFFA78BFA),
                labelStyle: TextStyle(
                  color: selected ? const Color(0xFF0A0F1C) : const Color(0xFFE2E8F0),
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                ),
                onSelected: (_) => _updateOrAddActiveObject(
                  obj.copyWith(dynamicImpactFactor: choice.$1),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          _simpleSlider(
            label: tr('Target Floor', '배치할 층'),
            valueText: '${obj.floor}F',
            value: obj.floor.toDouble(),
            min: 1,
            max: widget.config.stories.toDouble(),
            divisions: math.max(1, widget.config.stories - 1),
            onChanged: (v) =>
                _updateOrAddActiveObject(obj.copyWith(floor: v.round())),
          ),
          _simpleSlider(
            label: tr('Weight (kg / ton)', '장비 무게 (kg / 톤)'),
            valueText:
                '${obj.weightKg.toStringAsFixed(0)} kg (${obj.weightTon.toStringAsFixed(1)} t)',
            value: obj.weightKg.clamp(500, 15000),
            min: 500,
            max: 15000,
            divisions: 29,
            onChanged: (v) => _updateOrAddActiveObject(obj.copyWith(weightKg: v)),
          ),
          _simpleSlider(
            label: tr('Footprint Width × Depth', '바닥 접촉 크기 (가로 × 세로)'),
            valueText:
                '${obj.widthM.toStringAsFixed(1)} × ${obj.depthM.toStringAsFixed(1)} m',
            value: obj.widthM.clamp(0.6, 5.0),
            min: 0.6,
            max: 5.0,
            divisions: 22,
            onChanged: (v) => _updateOrAddActiveObject(
              obj.copyWith(
                widthM: v,
                depthM: (v * 0.8).clamp(0.6, 4.5),
              ),
            ),
          ),
          FilterChip(
            key: const Key('allCombosSafeMapToggle'),
            visualDensity: VisualDensity.compact,
            selected: _includeAllCombosSafeZone,
            selectedColor: const Color(0xFF0EA5E9).withValues(alpha: 0.28),
            checkmarkColor: const Color(0xFF38BDF8),
            backgroundColor: const Color(0xFF141E33),
            side: BorderSide(
              color: _includeAllCombosSafeZone
                  ? const Color(0xFF38BDF8)
                  : const Color(0xFF283B5E),
            ),
            label: Text(
              tr(
                'Include Seismic & Wind Envelope (LC1~LC7) in Safe Map',
                '지진·풍하중 전체 조합(LC1~LC7) 안전지도 반영',
              ),
              style: const TextStyle(fontSize: 10.5, color: Color(0xFFE2E8F0)),
            ),
            onSelected: (v) => setState(() => _includeAllCombosSafeZone = v),
          ),
          if (!hasPlacedObject)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _updateOrAddActiveObject(obj),
                  icon: const Icon(Icons.add_box_rounded, size: 15),
                  label: Text(
                    tr('Place Equipment on ${obj.floor}F Now', '${obj.floor}층에 장비 배치 및 안전 진단'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRightPaneTopBar(FloorSafeZoneMap safeMap) {
    final r = widget.plainReport;
    final scoreColor = switch (r.overallGrade) {
      SimpleSafetyGrade.safe => const Color(0xFF10B981),
      SimpleSafetyGrade.caution => const Color(0xFFF59E0B),
      SimpleSafetyGrade.danger => const Color(0xFFEF4444),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        border: Border(bottom: BorderSide(color: Color(0xFF1E2D4A))),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scoreColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: scoreColor.withValues(alpha: 0.7)),
                ),
                child: Text(
                  tr(
                    'Score ${r.safetyScore}/100 • ${r.overallGrade.badge}',
                    '안전점수 ${r.safetyScore}점 • ${r.overallGrade.badge}',
                  ),
                  style: TextStyle(
                    color: scoreColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 12,
                      color: Color(0xFF34D399),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      tr(
                        'Auto-Solved ${widget.result.solveTimeMs.toStringAsFixed(1)}ms',
                        '자동해석 완료 ${widget.result.solveTimeMs.toStringAsFixed(1)}ms',
                      ),
                      style: const TextStyle(
                        color: Color(0xFF6EE7B7),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                tr(
                  '${safeMap.floor}F Safe Area: ${safeMap.safeAreaPercent.toStringAsFixed(0)}%',
                  '${safeMap.floor}층 안전 배치 가능 면적: ${safeMap.safeAreaPercent.toStringAsFixed(0)}%',
                ),
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.onRunAnalysis != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: widget.onRunAnalysis,
                  icon: const Icon(Icons.play_arrow_rounded, size: 15),
                  label: Text(
                    tr('Analyze', '분석 실행'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
              if (widget.onOpenEngineeringLab != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    side: const BorderSide(color: Color(0xFF38BDF8)),
                    foregroundColor: const Color(0xFF38BDF8),
                  ),
                  onPressed: widget.onOpenEngineeringLab,
                  icon: const Icon(Icons.science_outlined, size: 14),
                  label: Text(
                    tr('Deep Lab', '정밀해석'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              SegmentedButton<bool>(
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: const Color(0xFF0B1120),
                  selectedBackgroundColor: const Color(0xFF38BDF8),
                  selectedForegroundColor: const Color(0xFF0A0F1C),
                  foregroundColor: const Color(0xFFCBD5E1),
                ),
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.map_outlined, size: 14),
                    label: Text(
                      tr('Safe Map', '안전지도'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.view_in_ar_rounded, size: 14),
                    label: Text(
                      tr('3D View', '3D 보기'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
                selected: {_show3DView},
                onSelectionChanged: (s) => setState(() => _show3DView = s.first),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveSafeZonePanel({
    required FloorSafeZoneMap safeMap,
    required PlacedObjectSpec activeObj,
    required bool hasPlacedObject,
  }) {
    return Container(
      color: const Color(0xFF0A1020),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.touch_app_rounded, size: 15, color: Color(0xFF34D399)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(
                    'Tap or drag anywhere on a GREEN zone to place "${activeObj.name}" safely (${safeMap.floor}F)',
                    '초록색 안전 구역을 터치·드래그하면 "${activeObj.name}"이(가) 즉시 배치되고 재진단됩니다 (${safeMap.floor}층)',
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const pad = 26.0;
                final availW = math.max(100.0, constraints.maxWidth - pad * 2);
                final availH = math.max(100.0, constraints.maxHeight - pad * 2);
                final scale = math.min(
                  availW / safeMap.totalWidthX,
                  availH / safeMap.totalDepthY,
                );
                final mapW = safeMap.totalWidthX * scale;
                final mapH = safeMap.totalDepthY * scale;
                final originX = (constraints.maxWidth - mapW) * 0.5;
                final originY = (constraints.maxHeight - mapH) * 0.5;

                void handlePointer(Offset localPos) {
                  final wx = ((localPos.dx - originX) / scale)
                      .clamp(activeObj.widthM * 0.5,
                          math.max(activeObj.widthM * 0.5, safeMap.totalWidthX - activeObj.widthM * 0.5));
                  final wy = (safeMap.totalDepthY - (localPos.dy - originY) / scale)
                      .clamp(activeObj.depthM * 0.5,
                          math.max(activeObj.depthM * 0.5, safeMap.totalDepthY - activeObj.depthM * 0.5));
                  _updateOrAddActiveObject(
                    activeObj.copyWith(
                      xM: double.parse(wx.toStringAsFixed(2)),
                      yM: double.parse(wy.toStringAsFixed(2)),
                    ),
                  );
                }

                return GestureDetector(
                  onTapDown: (d) => handlePointer(d.localPosition),
                  onPanUpdate: (d) => handlePointer(d.localPosition),
                  child: CustomPaint(
                    key: const Key('floorSafeZoneHeatmap'),
                    painter: _FloorSafeZoneHeatmapPainter(
                      safeMap: safeMap,
                      config: widget.config,
                      activeObject: hasPlacedObject ? activeObj : null,
                      originX: originX,
                      originY: originY,
                      scale: scale,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _legendChip(
                const Color(0xFF10B981),
                tr('Safe (<80%)', '안전 배치 가능 (<80%)'),
              ),
              _legendChip(
                const Color(0xFFF59E0B),
                tr('Caution / Spreader Plate (80~100%)', '주의 · 분산판 권장 (80~100%)'),
              ),
              _legendChip(
                const Color(0xFFEF4444),
                tr('Over Limit (>100%)', '위험 · 보강 필요 (>100%)'),
              ),
              _legendChip(
                const Color(0xFFFACC15),
                tr(
                  '★ Best Safe Spot (${safeMap.bestSafeX.toStringAsFixed(1)}, ${safeMap.bestSafeY.toStringAsFixed(1)}m)',
                  '★ 최적 안전 위치 (${safeMap.bestSafeX.toStringAsFixed(1)}, ${safeMap.bestSafeY.toStringAsFixed(1)}m)',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStep3AutoFixCard(List<AutoFixProposal> fixes) {
    return _stepCard(
      stepNumber: '3',
      title: tr('1-Click Auto-Fix & Safety Report', '원클릭 자동 해결사 & PDF 리포트'),
      color: const Color(0xFF10B981),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...fixes.map((fix) {
              final accent = switch (fix.kind) {
                AutoFixKind.moveToSafeSpot => const Color(0xFF10B981),
                AutoFixKind.spreaderPlate => const Color(0xFF38BDF8),
                AutoFixKind.upgradeStructure => const Color(0xFFA78BFA),
              };
              final icon = switch (fix.kind) {
                AutoFixKind.moveToSafeSpot => Icons.my_location_rounded,
                AutoFixKind.spreaderPlate => Icons.layers_outlined,
                AutoFixKind.upgradeStructure => Icons.auto_fix_high_rounded,
              };
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E182B),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 15, color: accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            fix.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${fix.beforeScore} → ${fix.afterScore}',
                            style: TextStyle(
                              color: accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      fix.subtitle,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            fix.impactSummary,
                            style: TextStyle(
                              color: accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          onPressed: () => widget.onConfigChanged(fix.patchedConfig),
                          child: Text(
                            tr('Apply Fix', '원클릭 적용'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: widget.onExportPdfReport,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                  label: Text(
                    tr('A4 PDF Report', 'A4 PDF 보고서'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.onSwitchToProMode,
                  icon: const Icon(Icons.engineering_rounded, size: 15),
                  label: Text(
                    tr('Open Pro CAE', '전문가 모드 전환'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ),
            ],
          ),
          if (widget.onExportEngineerPackage != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: const Key('easyExportEngineerZipButton'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF172B4D),
                  foregroundColor: const Color(0xFF7DD3FC),
                  side: const BorderSide(color: Color(0xFF38BDF8)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
                onPressed: widget.onExportEngineerPackage,
                icon: const Icon(Icons.folder_zip_rounded, size: 16),
                label: Text(
                  tr(
                    '1-Click Engineer Review Package (.zip: PDF+KDS+Midas+IFC)',
                    '원클릭 구조기술사 검토 패키지 (.zip: PDF+계산서+Midas+IFC)',
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDisclaimerCard() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF101829),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFF1F2F4D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFF94A3B8)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr(
                'Preliminary KDS 41 engineering screening. Final construction permitting requires review and stamp by a licensed structural engineer.',
                '본 결과는 KDS 41 기반 1차 예비 구조 시뮬레이션이며, 실제 시공 및 인허가 시 건축구조기술사의 최종 검토·날인이 필요합니다.',
              ),
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 10.5,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepCard({
    required String stepNumber,
    required String title,
    required Color color,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111A2E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1F2F4D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  border: Border.all(color: color),
                ),
                child: Text(
                  stepNumber,
                  style: TextStyle(
                    color: color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _simpleSlider({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueText,
              style: const TextStyle(
                color: Color(0xFF38BDF8),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: const SliderThemeData(
            trackHeight: 3,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: const Color(0xFF38BDF8),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _legendChip(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
          ),
        ),
      ],
    );
  }
}

class _FloorSafeZoneHeatmapPainter extends CustomPainter {
  final FloorSafeZoneMap safeMap;
  final BuildingConfig config;
  final PlacedObjectSpec? activeObject;
  final double originX;
  final double originY;
  final double scale;

  const _FloorSafeZoneHeatmapPainter({
    required this.safeMap,
    required this.config,
    required this.activeObject,
    required this.originX,
    required this.originY,
    required this.scale,
  });

  Offset _toCanvas(double wx, double wy) => Offset(
        originX + wx * scale,
        originY + (safeMap.totalDepthY - wy) * scale,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final dx = safeMap.totalWidthX / safeMap.nx;
    final dy = safeMap.totalDepthY / safeMap.ny;

    // 1. Draw green/amber/red safe-zone cells
    for (int iy = 0; iy < safeMap.ny; iy++) {
      for (int ix = 0; ix < safeMap.nx; ix++) {
        final r = safeMap.ratioGrid[iy][ix];
        final Color c;
        if (r <= 0.65) {
          c = const Color(0xFF10B981).withValues(alpha: 0.52);
        } else if (r <= 0.80) {
          c = const Color(0xFF34D399).withValues(alpha: 0.42);
        } else if (r <= 1.00) {
          c = const Color(0xFFF59E0B).withValues(alpha: 0.50);
        } else {
          c = const Color(0xFFEF4444).withValues(alpha: 0.58);
        }
        final topLeft = _toCanvas(ix * dx, (iy + 1) * dy);
        final botRight = _toCanvas((ix + 1) * dx, iy * dy);
        final rect = Rect.fromPoints(topLeft, botRight);
        canvas.drawRect(rect, Paint()..color = c);
        canvas.drawRect(
          rect,
          Paint()
            ..color = const Color(0xFF0F172A).withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6,
        );
      }
    }

    // 2. Draw structural beam grid lines & column squares
    final gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.45)
      ..strokeWidth = 1.4;
    for (final gx in config.gridX) {
      canvas.drawLine(
        _toCanvas(gx, 0),
        _toCanvas(gx, safeMap.totalDepthY),
        gridPaint,
      );
    }
    for (final gy in config.gridY) {
      canvas.drawLine(
        _toCanvas(0, gy),
        _toCanvas(safeMap.totalWidthX, gy),
        gridPaint,
      );
    }
    final colFill = Paint()..color = Colors.white;
    for (final gx in config.gridX) {
      for (final gy in config.gridY) {
        final p = _toCanvas(gx, gy);
        canvas.drawRect(
          Rect.fromCenter(center: p, width: 8, height: 8),
          colFill,
        );
      }
    }

    // 3. Draw optimal safe spot marker (★)
    final bestPos = _toCanvas(safeMap.bestSafeX, safeMap.bestSafeY);
    canvas.drawCircle(
      bestPos,
      10,
      Paint()..color = const Color(0xFFFACC15).withValues(alpha: 0.28),
    );
    canvas.drawCircle(
      bestPos,
      5,
      Paint()..color = const Color(0xFFFACC15),
    );

    // 4. Draw all placed equipment footprints on this floor (supports Multi-Equipment Arrays)
    for (final item in config.placedObjects) {
      if (item.floor != safeMap.floor) continue;
      final isActive = activeObject != null && item.id == activeObject!.id;
      final tl =
          _toCanvas(item.xM - item.widthM * 0.5, item.yM + item.depthM * 0.5);
      final br =
          _toCanvas(item.xM + item.widthM * 0.5, item.yM - item.depthM * 0.5);
      final objRect = Rect.fromPoints(tl, br);
      canvas.drawRect(
        objRect,
        Paint()
          ..color = (isActive
                  ? const Color(0xFF38BDF8)
                  : const Color(0xFFA78BFA))
              .withValues(alpha: isActive ? 0.58 : 0.44),
      );
      canvas.drawRect(
        objRect,
        Paint()
          ..color = isActive ? Colors.white : const Color(0xFFE2E8F0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.1 : 1.3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FloorSafeZoneHeatmapPainter oldDelegate) => true;
}
