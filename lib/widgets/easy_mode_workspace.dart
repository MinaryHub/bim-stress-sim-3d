import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/fem_solver.dart';
import '../engine/object_placement_analyzer.dart';
import '../engine/smart_auto_fixer.dart';
import '../engine/smart_building_estimator.dart';
import '../engine/smart_input_autofill.dart';
import '../models/structural_models.dart';
import '../theme/ui_tokens.dart';
import 'place_and_explain_widgets.dart';

/// Guided 3-Step Non-Expert Workspace ("Easy Mode"):
/// Runs the exact same Rust FFI FEM + KDS 41 engine underneath, but presents only:
///   1. Building & Real-World Scenario Selection (Manual Input, Drawing Auto-Fill, or 10-Sec Estimator)
///   2. Heavy Equipment / Custom Object Input & Interactive 2D Floor Safe-Zone Heatmap (Green/Amber/Red)
///   3. Plain-Language Load Explanation + Traffic-Light Safety Score + 1-Click Auto-Fix Proposals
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
  final Uint8List? blueprintImageBytes;
  final String? blueprintFileName;
  final void Function(Uint8List? bytes, String? fileName)?
      onBlueprintImageChanged;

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
    this.blueprintImageBytes,
    this.blueprintFileName,
    this.onBlueprintImageChanged,
  });

  @override
  State<EasyModeWorkspace> createState() => _EasyModeWorkspaceState();
}

class _EasyModeWorkspaceState extends State<EasyModeWorkspace> {
  bool _show3DView = false;
  bool _showSmartEstimator = false;
  bool _hasEstimatedBuilding = false;
  bool _showManualBuildingForm = false;
  bool _showManualEquipmentForm = false;
  String? _selectedObjectId;
  int? _previewFloor;
  BuildingEra _estEra = BuildingEra.kds2016Plus;
  SimpleBuildingUse _estUse = SimpleBuildingUse.office;
  FloorAreaTier _estArea = FloorAreaTier.medium;
  int _estStories = 5;
  bool _includeAllCombosSafeZone = false;
  List<AutoFilledField> _buildingAutoFilled = const [];
  List<AutoFilledField> _equipmentAutoFilled = const [];

  // Memoized FEM Safe-Zone Map, Auto-Fixes, Assessment, Easy Explanation & Uncertainty Band
  String? _cachedSignature;
  FloorSafeZoneMap? _cachedSafeMap;
  List<AutoFixProposal>? _cachedFixes;
  UncertaintySafetyBand? _cachedUncertaintyBand;
  ObjectThresholdAssessment? _cachedActiveAssessment;
  EasyLoadExplanation? _cachedEasyExplanation;

  PlacedObjectSpec get _activeObject {
    final objs = widget.config.placedObjects;
    if (objs.isNotEmpty) {
      if (_selectedObjectId != null) {
        for (final o in objs) {
          if (o.id == _selectedObjectId) return o;
        }
      }
      return objs.last;
    }
    final defaultFloor =
        (_previewFloor ?? math.min(3, widget.config.stories))
            .clamp(1, widget.config.stories);
    return PlacedObjectPresets.catalog.first.copyWith(
      floor: defaultFloor,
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
    _selectedObjectId = next.id;
    _previewFloor = next.floor;
    widget.onConfigChanged(widget.config.copyWith(placedObjects: list));
  }

  void _removePlacedObject(String id) {
    final list = widget.config.placedObjects.where((o) => o.id != id).toList();
    setState(() {
      if (_selectedObjectId == id) {
        _selectedObjectId = list.isEmpty ? null : list.last.id;
      }
    });
    widget.onConfigChanged(widget.config.copyWith(placedObjects: list));
  }

  void _addCustomObject(FloorSafeZoneMap safeMap, PlacedObjectSpec template) {
    final nextNum = widget.config.placedObjects.length + 1;
    final id = 'MY-${DateTime.now().microsecondsSinceEpoch % 100000}-$nextNum';
    final f = template.floor.clamp(1, widget.config.stories);
    final w = template.widthM.clamp(0.4, widget.config.totalWidthX);
    final d = template.depthM.clamp(0.4, widget.config.totalDepthY);
    final xM = safeMap.bestSafeX
        .clamp(w * 0.5, math.max(w * 0.5, widget.config.totalWidthX - w * 0.5));
    final yM = safeMap.bestSafeY
        .clamp(d * 0.5, math.max(d * 0.5, widget.config.totalDepthY - d * 0.5));
    final custom = PlacedObjectSpec(
      id: id,
      name: tr('My Equipment #$nextNum', '내 장비·물건 #$nextNum'),
      category: tr('Custom', '사용자 입력'),
      floor: f,
      xM: double.parse(xM.toStringAsFixed(2)),
      yM: double.parse(yM.toStringAsFixed(2)),
      widthM: double.parse(w.toStringAsFixed(2)),
      depthM: double.parse(d.toStringAsFixed(2)),
      heightM: 1.6,
      weightKg: 2500,
    );
    setState(() {
      _selectedObjectId = id;
      _showManualEquipmentForm = true;
      _equipmentAutoFilled = const [];
    });
    _updateOrAddActiveObject(custom);
  }

  void _applyScenario({
    required BuildingConfig baseBuilding,
    required PlacedObjectSpec presetObj,
    required int floor,
  }) {
    final f = floor.clamp(1, baseBuilding.stories);
    final id = 'EASY-${DateTime.now().millisecondsSinceEpoch % 10000}';
    final placed = presetObj.copyWith(
      id: id,
      floor: f,
      xM: double.parse((baseBuilding.totalWidthX * 0.5).toStringAsFixed(2)),
      yM: double.parse((baseBuilding.totalDepthY * 0.5).toStringAsFixed(2)),
    );
    setState(() {
      _selectedObjectId = id;
      _previewFloor = f;
      _buildingAutoFilled = const [];
      _equipmentAutoFilled = const [];
    });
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
              .clamp(
                o.widthM * 0.5,
                math.max(o.widthM * 0.5, estimated.totalWidthX - o.widthM * 0.5),
              )
              .toStringAsFixed(2),
        ),
        yM: double.parse(
          o.yM
              .clamp(
                o.depthM * 0.5,
                math.max(o.depthM * 0.5, estimated.totalDepthY - o.depthM * 0.5),
              )
              .toStringAsFixed(2),
        ),
      );
    }).toList();
    setState(() {
      _hasEstimatedBuilding = true;
      _buildingAutoFilled = const [];
    });
    widget.onConfigChanged(estimated.copyWith(placedObjects: adaptedObjs));
  }

  Future<void> _openBuildingDrawingAutoFill() async {
    final res = await showBuildingDrawingAutoFillDialog(
      context,
      baseConfig: widget.config,
    );
    if (!mounted || res == null) return;
    if (res.imageBytes != null || res.fileName != null) {
      widget.onBlueprintImageChanged?.call(res.imageBytes, res.fileName);
    }
    final auto = res.autoFill;
    if (auto != null) {
      setState(() {
        _hasEstimatedBuilding = false;
        _buildingAutoFilled = auto.detected;
        _showManualBuildingForm = true;
        if (auto.embeddedEquipment.isNotEmpty) {
          _selectedObjectId = auto.embeddedEquipment.last.id;
        }
      });
      widget.onConfigChanged(auto.config);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(auto.summary),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _openEquipmentSpecAutoFill(
    FloorSafeZoneMap safeMap,
    PlacedObjectSpec obj,
    bool hasPlacedObject,
  ) async {
    final res = await showEquipmentSpecAutoFillDialog(
      context,
      config: widget.config,
      defaultFloor: obj.floor,
    );
    if (!mounted || res == null) return;

    if (res.schedule != null && res.schedule!.isNotEmpty) {
      final sched = res.schedule!;
      setState(() {
        _selectedObjectId = sched.last.id;
        _showManualEquipmentForm = true;
        _equipmentAutoFilled = [
          AutoFilledField(
            key: 'schedule',
            label: tr('Schedule Items', '일람표 인식'),
            value: tr('${sched.length} items placed', '${sched.length}대 자동 배치'),
          ),
        ];
      });
      widget.onConfigChanged(
        widget.config.copyWith(
          placedObjects: [...widget.config.placedObjects, ...sched],
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Auto-placed ${sched.length} items from equipment schedule.',
              '장비 일람표에서 ${sched.length}대의 물건·장비를 자동 입력 및 배치했습니다.',
            ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    final single = res.single;
    if (single == null || !single.hasAny) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Could not extract equipment specs from text. Try entering weight/size manually.',
              '문구에서 장비 제원을 찾지 못했습니다. 아래 직접 입력 란을 이용해 주세요.',
            ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    final baseObj = hasPlacedObject
        ? obj
        : obj.copyWith(
            id: 'MY-${DateTime.now().microsecondsSinceEpoch % 100000}',
            xM: double.parse(safeMap.bestSafeX.toStringAsFixed(2)),
            yM: double.parse(safeMap.bestSafeY.toStringAsFixed(2)),
          );
    final applied = single.applyTo(baseObj, maxFloor: widget.config.stories);
    final w = applied.widthM.clamp(0.2, widget.config.totalWidthX);
    final d = applied.depthM.clamp(0.2, widget.config.totalDepthY);
    final nextObj = applied.copyWith(
      widthM: w,
      depthM: d,
      xM: applied.xM.clamp(w * 0.5, math.max(w * 0.5, widget.config.totalWidthX - w * 0.5)),
      yM: applied.yM.clamp(d * 0.5, math.max(d * 0.5, widget.config.totalDepthY - d * 0.5)),
    );
    setState(() {
      _equipmentAutoFilled = single.detected;
      _showManualEquipmentForm = true;
      _selectedObjectId = nextObj.id;
    });
    _updateOrAddActiveObject(nextObj);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Auto-filled ${single.detected.length} equipment properties for "${nextObj.name}".',
            '"${nextObj.name}"의 물리조건 ${single.detected.length}개를 자동 입력했습니다.',
          ),
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _ensureMemoized(PlacedObjectSpec obj) {
    final hasPlaced = widget.config.placedObjects.isNotEmpty;
    final sig = '${jsonEncode(widget.config.toJson())}|${AppL10n.lang.name}|'
        '${obj.id}|${obj.name}|${obj.floor}|${obj.xM.toStringAsFixed(2)}|'
        '${obj.yM.toStringAsFixed(2)}|${obj.weightKg.toStringAsFixed(1)}|'
        '${obj.widthM.toStringAsFixed(2)}|${obj.depthM.toStringAsFixed(2)}|'
        '${obj.dynamicImpactFactor.toStringAsFixed(2)}|${obj.isLiveLoad}|'
        '$_includeAllCombosSafeZone|$_showSmartEstimator|$_hasEstimatedBuilding|$hasPlaced';
    if (_cachedSignature == sig &&
        _cachedSafeMap != null &&
        _cachedFixes != null &&
        _cachedActiveAssessment != null &&
        _cachedEasyExplanation != null) {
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

    ObjectThresholdAssessment? matched;
    if (hasPlaced) {
      for (final a in widget.objectAssessments) {
        if (a.object.id == obj.id) {
          matched = a;
          break;
        }
      }
      matched ??= ObjectPlacementAnalyzer.assess(
        config: widget.config,
        currentResult: widget.result,
        target: obj,
      );
    } else {
      final previewCfg = widget.config.copyWith(placedObjects: [obj]);
      final previewRes = StructuralFemSolver.solve(previewCfg);
      matched = ObjectPlacementAnalyzer.assess(
        config: previewCfg,
        currentResult: previewRes,
        target: obj,
      );
    }

    final easyExplain = EasyLoadExplainer.explain(
      assessment: matched,
      config: widget.config,
    );

    _cachedSignature = sig;
    _cachedSafeMap = safeMap;
    _cachedFixes = autoFixes;
    _cachedUncertaintyBand = band;
    _cachedActiveAssessment = matched;
    _cachedEasyExplanation = easyExplain;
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
    final activeAssessment = _cachedActiveAssessment!;
    final easyExplanation = _cachedEasyExplanation!;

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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeaderBanner(),
                      const SizedBox(height: 12),
                      _buildVerdictScoreHero(),
                      const SizedBox(height: 12),
                      _buildStep1BuildingCard(),
                      const SizedBox(height: 12),
                      _buildStep2ObjectControls(obj, hasPlacedObject, safeMap),
                      const SizedBox(height: 12),
                      EasyLoadExplanationCard(
                        explanation: easyExplanation,
                        assessment: activeAssessment,
                        onMoveToSafeSpot: () => _updateOrAddActiveObject(
                          obj.copyWith(
                            xM: double.parse(safeMap.bestSafeX.toStringAsFixed(2)),
                            yM: double.parse(safeMap.bestSafeY.toStringAsFixed(2)),
                          ),
                        ),
                        onAddSpreaderPlate: () => _updateOrAddActiveObject(
                          obj.copyWith(
                            widthM: (obj.widthM + 0.6)
                                .clamp(0.4, widget.config.totalWidthX),
                            depthM: (obj.depthM + 0.6)
                                .clamp(0.4, widget.config.totalDepthY),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildStep3AutoFixCard(autoFixes),
                      const SizedBox(height: 12),
                      _buildDisclaimerCard(),
                    ],
                  ),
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
                          assessment: activeAssessment,
                          explanation: easyExplanation,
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeaderBanner(),
            const SizedBox(height: 10),
            _buildVerdictScoreHero(),
            const SizedBox(height: 10),
            _buildStep1BuildingCard(),
            const SizedBox(height: 10),
            _buildStep2ObjectControls(obj, hasPlacedObject, safeMap),
            const SizedBox(height: 10),
            _buildRightPaneTopBar(safeMap),
            SizedBox(
              height: 390,
              child: _show3DView
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: widget.embedded3DViewport,
                    )
                  : _buildInteractiveSafeZonePanel(
                      safeMap: safeMap,
                      activeObj: obj,
                      hasPlacedObject: hasPlacedObject,
                      assessment: activeAssessment,
                      explanation: easyExplanation,
                    ),
            ),
            const SizedBox(height: 10),
            EasyLoadExplanationCard(
              explanation: easyExplanation,
              assessment: activeAssessment,
              compact: true,
              onMoveToSafeSpot: () => _updateOrAddActiveObject(
                obj.copyWith(
                  xM: double.parse(safeMap.bestSafeX.toStringAsFixed(2)),
                  yM: double.parse(safeMap.bestSafeY.toStringAsFixed(2)),
                ),
              ),
              onAddSpreaderPlate: () => _updateOrAddActiveObject(
                obj.copyWith(
                  widthM:
                      (obj.widthM + 0.6).clamp(0.4, widget.config.totalWidthX),
                  depthM:
                      (obj.depthM + 0.6).clamp(0.4, widget.config.totalDepthY),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _buildStep3AutoFixCard(autoFixes),
            const SizedBox(height: 10),
            _buildDisclaimerCard(),
          ],
        ),
      ],
    );
  }

  Widget _buildHeaderBanner() {
    Widget stepPill(String num, String label, Color color) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 17,
            height: 17,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Text(
              num,
              style: TextStyle(
                color: color,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: UiTokens.textPrimary,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: UiTokens.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              stepPill('1', tr('Building', '건물'), UiTokens.accent),
              const Icon(
                Icons.chevron_right_rounded,
                size: 14,
                color: UiTokens.textMuted,
              ),
              stepPill('2', tr('Place', '배치'), UiTokens.warnText),
              const Icon(
                Icons.chevron_right_rounded,
                size: 14,
                color: UiTokens.textMuted,
              ),
              stepPill('3', tr('Explain & Fix', '설명·해결'), UiTokens.safeText),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            tr(
              'Pick a building, place equipment on a green floor zone, and read the plain-language explanation.',
              '건물을 고르고 초록 구역에 물건을 올리면 쉬운 하중 설명과 해결책이 바로 나옵니다.',
            ),
            style: const TextStyle(
              color: UiTokens.textMuted,
              fontSize: 10.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerdictScoreHero() {
    final r = widget.plainReport;
    final accent = switch (r.overallGrade) {
      SimpleSafetyGrade.safe => UiTokens.safe,
      SimpleSafetyGrade.caution => UiTokens.warn,
      SimpleSafetyGrade.danger => UiTokens.danger,
    };
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: UiTokens.cardDecoration(),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: (r.safetyScore / 100.0).clamp(0.0, 1.0),
                            strokeWidth: 3.5,
                            backgroundColor: UiTokens.bgSubtle,
                            color: accent,
                          ),
                          Text(
                            '${r.safetyScore}',
                            style: TextStyle(
                              color: accent,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            r.overallGrade.badge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            r.headline,
                            style: const TextStyle(
                              color: UiTokens.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            r.oneMinuteSummary,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: UiTokens.textSecondary,
                              fontSize: 11,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1BuildingCard() {
    final presets = BuildingPresets.all;
    final objCatalog = PlacedObjectPresets.catalog;
    final band = _cachedUncertaintyBand;
    final c = widget.config;
    final designFloorKgM2 = (c.liveLoadKNm2 * 1000.0 / 9.80665).round();

    return _stepCard(
      stepNumber: '1',
      title: tr('My Building (Manual or Drawing Auto-Fill)', '내 건물 선택 · 직접입력 · 도면 자동입력'),
      color: UiTokens.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: presets.map((p) {
              final selected = p.name == c.name;
              return ChoiceChip(
                label: Text(p.name, style: const TextStyle(fontSize: 11)),
                selected: selected,
                showCheckmark: false,
                backgroundColor: UiTokens.bgSubtle,
                selectedColor: UiTokens.accentSolid.withValues(alpha: 0.22),
                side: BorderSide(
                  color: selected
                      ? UiTokens.accent.withValues(alpha: 0.65)
                      : UiTokens.borderHairline,
                ),
                labelStyle: TextStyle(
                  color: selected ? UiTokens.accent : UiTokens.textPrimary,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
                onSelected: (_) {
                  setState(() {
                    _hasEstimatedBuilding = false;
                    _buildingAutoFilled = const [];
                  });
                  widget.onConfigChanged(p);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('easyUploadBuildingDrawingButton'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor:
                        UiTokens.accentSolid.withValues(alpha: 0.16),
                    foregroundColor: UiTokens.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  ),
                  onPressed: _openBuildingDrawingAutoFill,
                  icon: const Icon(Icons.upload_file_rounded, size: 15),
                  label: Text(
                    tr('Drawing Auto-Fill', '도면 올려 자동입력'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextButton.icon(
                  key: const Key('easyManualBuildingToggleButton'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: _showManualBuildingForm
                        ? UiTokens.accentSolid.withValues(alpha: 0.14)
                        : UiTokens.bgSubtle,
                    foregroundColor: _showManualBuildingForm
                        ? UiTokens.accent
                        : UiTokens.textPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(UiTokens.controlRadius),
                    ),
                  ),
                  onPressed: () => setState(
                    () => _showManualBuildingForm = !_showManualBuildingForm,
                  ),
                  icon: Icon(
                    _showManualBuildingForm
                        ? Icons.expand_less_rounded
                        : Icons.tune_rounded,
                    size: 15,
                  ),
                  label: Text(
                    tr('Edit Building Specs', '건물 조건 직접입력'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: UiTokens.bgCanvas,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              '${c.stories}F • ${c.totalWidthX.toStringAsFixed(1)}×${c.totalDepthY.toStringAsFixed(1)} m • '
              '${c.material.code.replaceFirst("CONC-", "")} • '
              '${tr("Slab", "바닥두께")} ${c.slabThicknessMm.round()}mm • '
              '${tr("Design Load", "설계하중")} $designFloorKgM2 kg/m²'
              '${widget.blueprintFileName != null ? " • ${widget.blueprintFileName}" : ""}',
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 10.5,
                height: 1.25,
              ),
            ),
          ),
          if (_buildingAutoFilled.isNotEmpty) ...[
            const SizedBox(height: 8),
            AutoFilledBadgesBanner(
              badgeKey: const Key('buildingAutoFillBadges'),
              title: tr(
                'Auto-Filled from Drawing (Editable Below)',
                '도면에서 자동 입력된 건물 물리조건',
              ),
              fields: _buildingAutoFilled,
              onClear: () => setState(() => _buildingAutoFilled = const []),
            ),
          ],
          if (_showManualBuildingForm) ...[
            const SizedBox(height: 8),
            BuildingPhysicalEditorCard(
              config: c,
              autoFilledFields: _buildingAutoFilled,
              onChanged: (next) {
                setState(() => _hasEstimatedBuilding = false);
                widget.onConfigChanged(next);
              },
            ),
          ],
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

  Widget _buildStep2ObjectControls(
    PlacedObjectSpec obj,
    bool hasPlacedObject,
    FloorSafeZoneMap safeMap,
  ) {
    final impactChoices = <(double, String)>[
      (1.0, tr('Static 1.0×', '정적 1.0×')),
      (1.25, tr('Rotating/Vib 1.25×', '회전·진동 1.25×')),
      (1.35, tr('Forklift/Move 1.35×', '지게차·주행 1.35×')),
    ];

    return _stepCard(
      stepNumber: '2',
      title: tr('My Equipment / Object (Weight · Size · Spot)', '내 물건·장비 추가 · 조건 입력 · 위치 놓기'),
      color: const Color(0xFFA78BFA),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                key: const Key('addCustomObjectButton'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor:
                      const Color(0xFFA78BFA).withValues(alpha: 0.22),
                  foregroundColor: const Color(0xFFDDD6FE),
                  side: const BorderSide(color: Color(0xFFA78BFA)),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                ),
                onPressed: () => _addCustomObject(safeMap, obj),
                icon: const Icon(Icons.add_box_rounded, size: 15),
                label: Text(
                  tr('+ Add My Item', '+ 내 물건·장비 추가'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('autoFillEquipmentSpecButton'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: const Color(0xFF7DD3FC),
                  side: const BorderSide(color: Color(0xFF38BDF8)),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                ),
                onPressed: () =>
                    _openEquipmentSpecAutoFill(safeMap, obj, hasPlacedObject),
                icon: const Icon(Icons.description_outlined, size: 14),
                label: Text(
                  tr('Spec/Drawing Auto-Fill', '장비 도면·제원 자동입력'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('manualEquipmentEditorToggle'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: _showManualEquipmentForm
                      ? const Color(0xFFA78BFA).withValues(alpha: 0.16)
                      : const Color(0xFF13203A),
                  foregroundColor: const Color(0xFFE2E8F0),
                  side: BorderSide(
                    color: _showManualEquipmentForm
                        ? const Color(0xFFA78BFA)
                        : const Color(0xFF334155),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                ),
                onPressed: () => setState(
                  () => _showManualEquipmentForm = !_showManualEquipmentForm,
                ),
                icon: Icon(
                  _showManualEquipmentForm
                      ? Icons.expand_less_rounded
                      : Icons.edit_note_rounded,
                  size: 15,
                ),
                label: Text(
                  tr('Direct Input', '직접입력'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (hasPlacedObject) ...[
            const SizedBox(height: 8),
            Text(
              tr(
                'Placed Items (${widget.config.placedObjects.length} — Tap to select, drag on floor map):',
                '배치된 물건·장비 (${widget.config.placedObjects.length}개 — 눌러 선택 후 바닥 지도에서 이동):',
              ),
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: widget.config.placedObjects.map((o) {
                final selected = o.id == obj.id;
                return InputChip(
                  visualDensity: VisualDensity.compact,
                  selected: selected,
                  selectedColor:
                      const Color(0xFFA78BFA).withValues(alpha: 0.28),
                  backgroundColor: const Color(0xFF152036),
                  side: BorderSide(
                    color: selected
                        ? const Color(0xFFA78BFA)
                        : const Color(0xFF283B5E),
                  ),
                  label: Text(
                    '${o.floor}F • ${o.name} (${o.weightTon.toStringAsFixed(1)}t)',
                    style: TextStyle(
                      color: selected ? Colors.white : const Color(0xFFCBD5E1),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => setState(() {
                    _selectedObjectId = o.id;
                    _previewFloor = o.floor;
                  }),
                  onDeleted: () => _removePlacedObject(o.id),
                  deleteIconColor: const Color(0xFF94A3B8),
                );
              }).toList(),
            ),
          ],
          if (_equipmentAutoFilled.isNotEmpty) ...[
            const SizedBox(height: 8),
            AutoFilledBadgesBanner(
              badgeKey: const Key('equipmentAutoFillBadges'),
              title: tr(
                'Auto-Filled Equipment Properties',
                '제원표·도면에서 자동 입력된 장비 물리조건',
              ),
              fields: _equipmentAutoFilled,
              onClear: () => setState(() => _equipmentAutoFilled = const []),
            ),
          ],
          if (_showManualEquipmentForm) ...[
            const SizedBox(height: 8),
            EquipmentPhysicalEditorCard(
              config: widget.config,
              object: obj,
              autoFilledFields: _equipmentAutoFilled,
              bestSafeSpot: (safeMap.bestSafeX, safeMap.bestSafeY),
              onSnapNearColumn: () => _updateOrAddActiveObject(
                EasyLoadExplainer.snapNextToColumn(widget.config, obj),
              ),
              onChanged: (next) {
                setState(() => _selectedObjectId = next.id);
                _updateOrAddActiveObject(next);
              },
            ),
          ],
          const SizedBox(height: 8),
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
          if (widget.config.stories > 1)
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
            value: obj.weightKg.clamp(100, 15000),
            min: 100,
            max: 15000,
            divisions: 149,
            onChanged: (v) => _updateOrAddActiveObject(
              obj.copyWith(weightKg: (v / 100).round() * 100.0),
            ),
          ),
          _simpleSlider(
            label: tr('Footprint Width (W)', '바닥 접촉 가로 (W)'),
            valueText: '${obj.widthM.toStringAsFixed(1)} m',
            value: obj.widthM.clamp(0.4, 5.0),
            min: 0.4,
            max: 5.0,
            divisions: 23,
            onChanged: (v) => _updateOrAddActiveObject(
              obj.copyWith(widthM: double.parse(v.toStringAsFixed(1))),
            ),
          ),
          _simpleSlider(
            label: tr('Footprint Depth (D)', '바닥 접촉 세로 (D)'),
            valueText: '${obj.depthM.toStringAsFixed(1)} m',
            value: obj.depthM.clamp(0.4, 5.0),
            min: 0.4,
            max: 5.0,
            divisions: 23,
            onChanged: (v) => _updateOrAddActiveObject(
              obj.copyWith(depthM: double.parse(v.toStringAsFixed(1))),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: UiTokens.bgChrome,
        border: Border(bottom: BorderSide(color: UiTokens.borderHairline)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6.5,
                    height: 6.5,
                    decoration: const BoxDecoration(
                      color: UiTokens.safe,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr(
                      '${safeMap.floor}F Safe Area ${safeMap.safeAreaPercent.toStringAsFixed(0)}%',
                      '${safeMap.floor}층 안전 면적 ${safeMap.safeAreaPercent.toStringAsFixed(0)}%',
                    ),
                    style: const TextStyle(
                      color: UiTokens.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Text(
                '${widget.result.solveTimeMs.toStringAsFixed(1)} ms',
                style: const TextStyle(
                  color: UiTokens.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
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
                    backgroundColor: UiTokens.accentSolid,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: widget.onRunAnalysis,
                  icon: const Icon(Icons.play_arrow_rounded, size: 14),
                  label: Text(
                    tr('Analyze', '분석 실행'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              if (widget.onOpenEngineeringLab != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    backgroundColor: UiTokens.bgSubtle,
                    foregroundColor: UiTokens.textSecondary,
                  ),
                  onPressed: widget.onOpenEngineeringLab,
                  icon: const Icon(Icons.science_outlined, size: 13.5),
                  label: Text(
                    tr('Deep Lab', '정밀해석'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  backgroundColor: UiTokens.bgCanvas,
                  selectedBackgroundColor: UiTokens.bgSubtle,
                  selectedForegroundColor: UiTokens.textPrimary,
                  foregroundColor: UiTokens.textSecondary,
                  side: const BorderSide(color: UiTokens.borderHairline),
                ),
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.map_outlined, size: 13.5),
                    label: Text(
                      tr('Safe Map', '안전지도'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.view_in_ar_rounded, size: 13.5),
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
    required ObjectThresholdAssessment assessment,
    required EasyLoadExplanation explanation,
  }) {
    final verdictColor = switch (explanation.grade) {
      SimpleSafetyGrade.safe => const Color(0xFF10B981),
      SimpleSafetyGrade.caution => const Color(0xFFF59E0B),
      SimpleSafetyGrade.danger => const Color(0xFFEF4444),
    };

    return Container(
      color: const Color(0xFF0A1020),
      padding: const EdgeInsets.all(12),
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
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int f = 1; f <= widget.config.stories; f++)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${f}F', style: const TextStyle(fontSize: 10)),
                      selected: safeMap.floor == f,
                      selectedColor: const Color(0xFFA78BFA),
                      labelStyle: TextStyle(
                        color: safeMap.floor == f
                            ? const Color(0xFF0A0F1C)
                            : const Color(0xFFCBD5E1),
                        fontWeight: safeMap.floor == f
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                      onSelected: (_) {
                        if (hasPlacedObject) {
                          _updateOrAddActiveObject(activeObj.copyWith(floor: f));
                        } else {
                          setState(() => _previewFloor = f);
                        }
                      },
                    ),
                  ),
                const SizedBox(width: 4),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.star_rounded,
                      size: 13, color: Color(0xFFFACC15)),
                  label: Text(
                    tr('★ Best Spot', '★ 최적 위치'),
                    style: const TextStyle(fontSize: 10, color: Colors.white),
                  ),
                  backgroundColor: const Color(0xFF15253E),
                  side: const BorderSide(color: Color(0xFFFACC15)),
                  onPressed: () => _updateOrAddActiveObject(
                    activeObj.copyWith(
                      xM: double.parse(safeMap.bestSafeX.toStringAsFixed(2)),
                      yM: double.parse(safeMap.bestSafeY.toStringAsFixed(2)),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.my_location_rounded,
                      size: 13, color: Color(0xFF34D399)),
                  label: Text(
                    tr('Near Column', '기둥 옆'),
                    style: const TextStyle(fontSize: 10, color: Colors.white),
                  ),
                  backgroundColor: const Color(0xFF15253E),
                  side: const BorderSide(color: Color(0xFF34D399)),
                  onPressed: () => _updateOrAddActiveObject(
                    EasyLoadExplainer.snapNextToColumn(widget.config, activeObj),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const pad = 22.0;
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

                (double, double) toWorld(Offset localPos) {
                  final wx = ((localPos.dx - originX) / scale).clamp(
                    activeObj.widthM * 0.5,
                    math.max(activeObj.widthM * 0.5,
                        safeMap.totalWidthX - activeObj.widthM * 0.5),
                  );
                  final wy = (safeMap.totalDepthY - (localPos.dy - originY) / scale)
                      .clamp(
                    activeObj.depthM * 0.5,
                    math.max(activeObj.depthM * 0.5,
                        safeMap.totalDepthY - activeObj.depthM * 0.5),
                  );
                  return (wx.toDouble(), wy.toDouble());
                }

                void handleTapDown(Offset localPos) {
                  final rawX = (localPos.dx - originX) / scale;
                  final rawY = safeMap.totalDepthY - (localPos.dy - originY) / scale;
                  if (hasPlacedObject) {
                    for (final item in widget.config.placedObjects.reversed) {
                      if (item.floor != safeMap.floor || item.id == activeObj.id) {
                        continue;
                      }
                      if ((rawX - item.xM).abs() <= item.widthM * 0.5 + 0.25 &&
                          (rawY - item.yM).abs() <= item.depthM * 0.5 + 0.25) {
                        setState(() {
                          _selectedObjectId = item.id;
                          _previewFloor = item.floor;
                        });
                        return;
                      }
                    }
                  }
                  final (wx, wy) = toWorld(localPos);
                  _updateOrAddActiveObject(
                    activeObj.copyWith(
                      xM: double.parse(wx.toStringAsFixed(2)),
                      yM: double.parse(wy.toStringAsFixed(2)),
                    ),
                  );
                }

                void handlePan(Offset localPos) {
                  final (wx, wy) = toWorld(localPos);
                  _updateOrAddActiveObject(
                    activeObj.copyWith(
                      xM: double.parse(wx.toStringAsFixed(2)),
                      yM: double.parse(wy.toStringAsFixed(2)),
                    ),
                  );
                }

                return Stack(
                  children: [
                    if (widget.blueprintImageBytes != null)
                      Positioned(
                        left: originX,
                        top: originY,
                        width: mapW,
                        height: mapH,
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: 0.34,
                            child: Image.memory(
                              widget.blueprintImageBytes!,
                              fit: BoxFit.fill,
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: GestureDetector(
                        onTapDown: (d) => handleTapDown(d.localPosition),
                        onPanUpdate: (d) => handlePan(d.localPosition),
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
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Container(
            key: const Key('safeMapLiveReadoutStrip'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF0F192D),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: verdictColor.withValues(alpha: 0.55)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  '(${activeObj.xM.toStringAsFixed(1)}, ${activeObj.yM.toStringAsFixed(1)}m) • '
                  '${tr("Pressure", "바닥압력")} ${activeObj.contactPressureKgfM2.round()} kg/m² • '
                  '${tr("Nearest Col", "최근접기둥")} ${explanation.nearestColumnSharePercent}% • '
                  '${tr("Max Safe", "이 자리 한계")} ${assessment.allowableMaxWeightKg.round()} kg',
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${explanation.grade.badge} (${(assessment.governingRatio * 100).toStringAsFixed(0)}%)',
                  style: TextStyle(
                    color: verdictColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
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
      color: UiTokens.safe,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < fixes.length; i++) ...[
            Builder(builder: (context) {
              final fix = fixes[i];
              final accent = switch (fix.kind) {
                AutoFixKind.moveToSafeSpot => UiTokens.safeText,
                AutoFixKind.spreaderPlate => UiTokens.accent,
                AutoFixKind.upgradeStructure => const Color(0xFFA78BFA),
              };
              final icon = switch (fix.kind) {
                AutoFixKind.moveToSafeSpot => Icons.my_location_rounded,
                AutoFixKind.spreaderPlate => Icons.layers_outlined,
                AutoFixKind.upgradeStructure => Icons.auto_fix_high_rounded,
              };
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 15, color: accent),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            fix.title,
                            style: const TextStyle(
                              color: UiTokens.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${fix.beforeScore} → ${fix.afterScore}',
                            style: TextStyle(
                              color: accent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Padding(
                      padding: const EdgeInsets.only(left: 22),
                      child: Text(
                        fix.subtitle,
                        style: const TextStyle(
                          color: UiTokens.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Padding(
                      padding: const EdgeInsets.only(left: 22),
                      child: Row(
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
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: UiTokens.bgSubtle,
                              foregroundColor: UiTokens.textPrimary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                            ),
                            onPressed: () =>
                                widget.onConfigChanged(fix.patchedConfig),
                            child: Text(
                              tr('Apply Fix', '원클릭 적용'),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
            if (i < fixes.length - 1)
              const Divider(height: 1, color: UiTokens.borderHairline),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: UiTokens.accentSolid,
                    foregroundColor: Colors.white,
                  ),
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
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: UiTokens.borderStrong),
                    foregroundColor: UiTokens.textPrimary,
                  ),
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
              child: TextButton.icon(
                key: const Key('easyExportEngineerZipButton'),
                style: TextButton.styleFrom(
                  backgroundColor: UiTokens.bgSubtle,
                  foregroundColor: UiTokens.accent,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(UiTokens.controlRadius),
                  ),
                ),
                onPressed: widget.onExportEngineerPackage,
                icon: const Icon(Icons.folder_zip_rounded, size: 15),
                label: Text(
                  tr(
                    '1-Click Engineer Review Package (.zip: PDF+KDS+Midas+IFC)',
                    '원클릭 구조기술사 검토 패키지 (.zip: PDF+계산서+Midas+IFC)',
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: UiTokens.cardDecoration(
        color: UiTokens.bgChrome,
        radius: 10,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 14, color: UiTokens.textMuted),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              tr(
                'Preliminary KDS 41 engineering screening. Final construction permitting requires review and stamp by a licensed structural engineer.',
                '본 결과는 KDS 41 기반 1차 예비 구조 시뮬레이션이며, 실제 시공 및 인허가 시 건축구조기술사의 최종 검토·날인이 필요합니다.',
              ),
              style: const TextStyle(
                color: UiTokens.textMuted,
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
      padding: const EdgeInsets.all(14),
      decoration: UiTokens.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  stepNumber,
                  style: TextStyle(
                    color: color,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: UiTokens.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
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

      final shortName = item.name.length > 14
          ? '${item.name.substring(0, 14)}…'
          : item.name;
      final weightStr = item.weightKg >= 1000
          ? '${item.weightTon.toStringAsFixed(1)}t'
          : '${item.weightKg.round()}kg';
      final tp = TextPainter(
        text: TextSpan(
          text: '$shortName\n$weightStr',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            height: 1.15,
            fontFamily: 'Roboto',
            fontFamilyFallback: ['Noto Sans KR', 'Malgun Gothic', 'Apple SD Gothic Neo'],
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(96.0, objRect.width));
      final tagPos = Offset(
        objRect.center.dx - tp.width * 0.5,
        (objRect.top - tp.height - 3) >= 2
            ? objRect.top - tp.height - 3
            : objRect.center.dy - tp.height * 0.5,
      );
      final tagBg = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          tagPos.dx - 4,
          tagPos.dy - 2,
          tp.width + 8,
          tp.height + 4,
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        tagBg,
        Paint()..color = const Color(0xFF0A0F1C).withValues(alpha: 0.85),
      );
      tp.paint(canvas, tagPos);
    }
  }

  @override
  bool shouldRepaint(covariant _FloorSafeZoneHeatmapPainter oldDelegate) => true;
}
