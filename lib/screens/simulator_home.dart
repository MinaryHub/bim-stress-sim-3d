import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/analysis_pipeline.dart';
import '../engine/auto_updater.dart';
import '../engine/file_saver.dart';
import '../engine/object_placement_analyzer.dart';
import '../engine/pdf_report_generator.dart';
import '../engine/project_store.dart';
import '../engine/version_manager.dart';
import '../models/structural_models.dart';
import '../theme/app_theme.dart';
import '../widgets/commercial_suite_panel.dart';
import '../widgets/config_panel.dart';
import '../widgets/mobile_sheets.dart';
import '../widgets/object_blueprint_panel.dart';
import '../widgets/results_panel.dart';
import '../widgets/version_update_dialog.dart';
import '../widgets/viewport_3d.dart';

/// Breakpoints for the adaptive shell.
abstract final class _Breakpoints {
  static const double tablet = 720;
  static const double desktop = 1060;
}

class SimulatorHomeScreen extends StatefulWidget {
  final bool enableAutoUpdateCheckOnStart;

  /// When true, FEM re-analysis runs in a background isolate via `compute`
  /// and results are applied when ready (latest request wins).
  final bool backgroundAnalysis;

  const SimulatorHomeScreen({
    super.key,
    this.enableAutoUpdateCheckOnStart = true,
    this.backgroundAnalysis = true,
  });

  @override
  State<SimulatorHomeScreen> createState() => _SimulatorHomeScreenState();
}

class _SimulatorHomeScreenState extends State<SimulatorHomeScreen> {
  late BuildingConfig _config;
  late SimulationResult _result;
  late final ValueNotifier<SimulationResult> _resultNotifier;

  /// Bumped on every state change so open dialogs / sheets rebuild with
  /// fresh data instead of showing a stale snapshot.
  final ValueNotifier<int> _uiRevision = ValueNotifier<int>(0);

  Viewport3DOptions _viewOptions = const Viewport3DOptions();
  int? _selectedMemberId;
  int _mobileTab = 0;
  int _leftPanelMode = 0; // 0: 사물·도면 배치, 1: 상세 구조설정
  bool _mobileImmersive3D = false;
  bool _showLeftPanel = true;
  bool _showRightPanel = true;
  Uint8List? _blueprintImageBytes;
  String? _blueprintFileName;

  // Phase 4 Commercial & Non-Expert Explainer state
  bool _easyExplainMode = true;
  UnitSystem _unitSystem = UnitSystem.si;
  List<SlabOpening> _slabOpenings = const [];
  double _equipmentRpm = 0.0;
  double _loadScaleMultiplier = 1.0;
  BlueprintCalibration _calibration = const BlueprintCalibration();
  bool _exportingPdf = false;
  DateTime? _lastSavedAt;

  late List<ObjectThresholdAssessment> _objectAssessments;
  late PlateSlabFemResult _plateResult;
  late ModalVibrationResult _modalResult;
  late PlainLanguageReport _plainReport;
  EnvelopeAnalysisResult? _envelopeResult;
  MovingPathAnalysisResult? _movingPathResult;
  List<ObjectClearanceWarning> _clearanceWarnings = const [];

  // Background analysis bookkeeping (latest request wins).
  int _requestSeq = 0;
  int _appliedSeq = 0;
  bool _analysisInFlight = false;
  _PendingAnalysis? _queuedAnalysis;
  BuildingConfig? _lastGoodConfig;
  double _lastPipelineMs = 0.0;
  bool _runningEnvelope = false;
  bool _runningMovingPath = false;

  Timer? _persistDebounce;

  // Undo / Redo engineering state stack
  final List<BuildingConfig> _undoStack = [];
  final List<BuildingConfig> _redoStack = [];
  BaselineSnapshot? _baseline;

  // ISO 19650 Project Revision History & Auto-Updater state
  final List<ProjectRevision> _revisions = [];
  UpdateCheckResult? _latestUpdateCheck;

  bool get _isBusy =>
      _analysisInFlight || _runningEnvelope || _runningMovingPath || _exportingPdf;

  @override
  void initState() {
    super.initState();
    _config = BuildingPresets.rcOffice5F;
    final bundle = runAnalysisPipeline(_buildRequest(_config));
    _resultNotifier = ValueNotifier<SimulationResult>(bundle.result);
    _assignBundle(bundle);
    _lastGoodConfig = _config;
    _revisions.add(
      ProjectRevisionManager.createRevision(
        existing: _revisions,
        result: _result,
        note: '초기 기준 모델 생성 (RC 5F 코어벽)',
        status: Iso19650Status.wip,
      ),
    );
    if (widget.enableAutoUpdateCheckOnStart) {
      _restoreWorkspaceQuietly();
      _checkUpdateQuietly();
    }
  }

  @override
  void dispose() {
    _persistDebounce?.cancel();
    _resultNotifier.dispose();
    _uiRevision.dispose();
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _uiRevision.value++;
  }

  // ---------------------------------------------------------------------------
  // Analysis pipeline
  // ---------------------------------------------------------------------------

  BuildingConfig _effectiveConfig(BuildingConfig raw) {
    if (_loadScaleMultiplier == 1.0) return raw;
    return raw.copyWith(
      placedObjects: raw.placedObjects
          .map((o) => o.copyWith(weightKg: o.weightKg * _loadScaleMultiplier))
          .toList(),
    );
  }

  AnalysisRequest _buildRequest(
    BuildingConfig raw, {
    SimulationResult? reuse,
  }) {
    return AnalysisRequest(
      config: reuse?.config ?? _effectiveConfig(raw),
      openings: _slabOpenings,
      equipmentRpm: _equipmentRpm,
      floorFilter: _viewOptions.floorFilter,
      envelopeResult: _envelopeResult,
      movingPathResult: _movingPathResult,
      reuseResult: reuse,
    );
  }

  void _assignBundle(AnalysisBundle b) {
    _result = b.result;
    _objectAssessments = b.objectAssessments;
    _plateResult = b.plateResult;
    _modalResult = b.modalResult;
    _clearanceWarnings = b.clearanceWarnings;
    _plainReport = b.plainReport;
    _lastPipelineMs = b.pipelineMs;
  }

  /// Schedules a full re-analysis for [raw]. In background mode the solve runs
  /// in an isolate; requests issued while one is in flight are coalesced so a
  /// dragged slider only ever solves the most recent value.
  void _requestAnalysis(BuildingConfig raw, {bool reuseResult = false}) {
    final seq = ++_requestSeq;
    final request = _buildRequest(raw, reuse: reuseResult ? _result : null);
    final pending = _PendingAnalysis(seq, raw, request);

    if (!widget.backgroundAnalysis) {
      try {
        _applyAnalysis(pending, runAnalysisPipeline(request));
      } catch (e) {
        _handleAnalysisError(e);
      }
      return;
    }

    if (_analysisInFlight) {
      _queuedAnalysis = pending;
      return;
    }
    _launchAnalysis(pending);
  }

  Future<void> _launchAnalysis(_PendingAnalysis pending) async {
    setState(() => _analysisInFlight = true);
    try {
      final bundle = await compute(runAnalysisPipeline, pending.request);
      if (!mounted) return;
      _applyAnalysis(pending, bundle);
    } catch (e) {
      if (!mounted) return;
      _handleAnalysisError(e);
    } finally {
      if (mounted) {
        final next = _queuedAnalysis;
        _queuedAnalysis = null;
        if (next != null) {
          _launchAnalysis(next);
        } else {
          setState(() => _analysisInFlight = false);
        }
      }
    }
  }

  void _applyAnalysis(_PendingAnalysis pending, AnalysisBundle bundle) {
    if (pending.seq < _appliedSeq) return;
    _appliedSeq = pending.seq;
    setState(() {
      _assignBundle(bundle);
      _resultNotifier.value = bundle.result;
      _lastGoodConfig = pending.rawConfig;
      if (_selectedMemberId != null &&
          !bundle.result.members.any((m) => m.id == _selectedMemberId)) {
        _selectedMemberId = null;
      }
    });
  }

  void _handleAnalysisError(Object error) {
    final fallback = _lastGoodConfig;
    setState(() {
      if (fallback != null) _config = fallback;
    });
    _showSnack(
      '해석에 실패해 직전 모델로 되돌렸습니다: $error',
      icon: Icons.error_outline_rounded,
      color: AppColors.dangerText,
    );
  }

  // ---------------------------------------------------------------------------
  // Workspace persistence & update check
  // ---------------------------------------------------------------------------

  Future<void> _restoreWorkspaceQuietly() async {
    final saved = await ProjectWorkspaceStore.loadWorkspace();
    if (!mounted || saved == null) return;
    try {
      final cfgMap = saved['config'];
      if (cfgMap is Map<String, dynamic>) {
        final restoredCfg = BuildingConfig.fromJson(cfgMap);
        final rawOpenings = saved['openings'];
        final restoredOpenings = rawOpenings is List
            ? rawOpenings
                .whereType<Map<String, dynamic>>()
                .map(SlabOpening.fromJson)
                .toList()
            : <SlabOpening>[];
        final easyMode = (saved['easyExplainMode'] as bool?) ?? true;
        final unitIdx = ((saved['unitSystemIndex'] as num?) ?? 0).toInt();
        final restoredUnit = UnitSystem
            .values[unitIdx.clamp(0, UnitSystem.values.length - 1)];
        final themeName = saved['themeMode'];
        if (themeName is String) {
          AppThemeController.mode.value = AppThemeController.fromName(themeName);
        }

        setState(() {
          _slabOpenings = restoredOpenings;
          _easyExplainMode = easyMode;
          _unitSystem = restoredUnit;
          _config = restoredCfg;
        });
        _requestAnalysis(restoredCfg);
      }
    } catch (_) {
      // Ignore corrupt workspace cache cleanly
    }
  }

  /// Debounced so a dragged slider writes the workspace once, not 60×/s.
  void _persistWorkspaceQuietly() {
    if (!widget.enableAutoUpdateCheckOnStart) return;
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 700), () {
      ProjectWorkspaceStore.saveWorkspace({
        'version': AppVersionInfo.currentVersion,
        'savedAt': DateTime.now().toIso8601String(),
        'config': _config.toJson(),
        'openings': _slabOpenings.map((o) => o.toJson()).toList(),
        'easyExplainMode': _easyExplainMode,
        'unitSystemIndex': _unitSystem.index,
        'themeMode': AppThemeController.mode.value.name,
      }).then((ok) {
        if (ok && mounted) {
          setState(() => _lastSavedAt = DateTime.now());
        }
      });
    });
  }

  Future<void> _checkUpdateQuietly() async {
    final res = await AutoUpdaterService.checkForUpdate();
    if (!mounted) return;
    setState(() => _latestUpdateCheck = res);
  }

  // ---------------------------------------------------------------------------
  // Model mutations
  // ---------------------------------------------------------------------------

  void _updateConfig(BuildingConfig next, {bool recordUndo = true}) {
    setState(() {
      if (recordUndo) {
        _undoStack.add(_config);
        if (_undoStack.length > 50) _undoStack.removeAt(0);
        _redoStack.clear();
      }
      _config = next;
      _envelopeResult = null;
      _movingPathResult = null;
      if (_viewOptions.floorFilter != null &&
          _viewOptions.floorFilter! > next.stories) {
        _viewOptions = _viewOptions.copyWith(clearFloorFilter: true);
      }
    });
    _requestAnalysis(next);
    _persistWorkspaceQuietly();
  }

  /// Re-runs only the derived analytics (plate / modal / explainer) on the
  /// current frame result, e.g. after openings, RPM or floor isolation change.
  void _refreshAnalytics() => _requestAnalysis(_config, reuseResult: true);

  void _undo() {
    if (_undoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    final prev = _undoStack.removeLast();
    _redoStack.add(_config);
    _updateConfig(prev, recordUndo: false);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    final next = _redoStack.removeLast();
    _undoStack.add(_config);
    _updateConfig(next, recordUndo: false);
  }

  void _handleMemberOverride(String tag, MemberOverride? ov) {
    final nextOverrides =
        Map<String, MemberOverride>.from(_config.memberOverrides);
    if (ov == null) {
      nextOverrides.remove(tag);
    } else {
      nextOverrides[tag] = ov;
    }
    _updateConfig(_config.copyWith(memberOverrides: nextOverrides));
  }

  void _showSnack(String message, {IconData? icon, Color? color}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        // Keep toasts compact on wide layouts instead of spanning the window.
        width: wide ? 480 : null,
        content: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: color ?? AppColors.accent),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  void _addRfiPin(RfiPinSpec pin) {
    _updateConfig(_config.copyWith(rfiPins: [..._config.rfiPins, pin]));
    _showSnack(
      '3D RFI 핀 등록됨: ${pin.title} (${pin.floor}F)',
      icon: Icons.push_pin_rounded,
    );
  }

  void _focusCriticalMember({bool openSheetOnMobile = false}) {
    final cm = _result.criticalMember;
    if (cm == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selectedMemberId = cm.id;
      _mobileTab = 0;
      _mobileImmersive3D = false;
    });
    if (openSheetOnMobile) {
      _openMobileMemberSheet(cm.tag);
    }
  }

  Future<void> _openMobileMemberSheet([String? overrideTag]) async {
    final targetMember = overrideTag != null
        ? _result.members.cast<MemberResult?>().firstWhere(
              (m) => m?.tag == overrideTag,
              orElse: () => null,
            )
        : (_selectedMemberId == null
            ? null
            : _result.members.cast<MemberResult?>().firstWhere(
                  (m) => m?.id == _selectedMemberId,
                  orElse: () => null,
                ));
    if (targetMember == null) return;
    final memberTag = targetMember.tag;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ValueListenableBuilder<SimulationResult>(
        valueListenable: _resultNotifier,
        builder: (ctx, liveResult, _) {
          final liveMember = liveResult.members.cast<MemberResult?>().firstWhere(
                (m) => m?.tag == memberTag,
                orElse: () => null,
              );
          if (liveMember == null) {
            return const SizedBox.shrink();
          }
          return MobileMemberInspectorSheet(
            result: liveResult,
            member: liveMember,
            onMemberOverrideChanged: _handleMemberOverride,
            onAddRfiPin: _addRfiPin,
          );
        },
      ),
    );
  }

  Future<void> _openMobileQuickFieldSheet() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ListenableBuilder(
        listenable: _uiRevision,
        builder: (_, _) => MobileQuickFieldSheet(
          config: _config,
          onConfigChanged: _updateConfig,
          onCaptureBaseline: _captureBaseline,
          onCommitRevision: _commitRevision,
        ),
      ),
    );
  }

  void _captureBaseline() {
    setState(() {
      _baseline =
          BaselineSnapshot.fromResult('기준안 (${_config.name})', _result);
    });
    _showSnack(
      '현재 모델이 보강 전 기준안(Baseline)으로 저장되었습니다.',
      icon: Icons.bookmark_added_rounded,
    );
  }

  void _commitRevision(String note, Iso19650Status status) {
    final rev = ProjectRevisionManager.createRevision(
      existing: _revisions,
      result: _result,
      note: note,
      status: status,
    );
    setState(() => _revisions.add(rev));
    _showSnack(
      '리비전 ${rev.revisionCode} (${rev.status.code})가 저장되었습니다.',
      icon: Icons.save_rounded,
    );
  }

  void _promoteRevision(ProjectRevision rev) {
    final idx = _revisions.indexOf(rev);
    if (idx < 0) return;
    final nextCode = ProjectRevisionManager.nextRevisionCode(
      _revisions,
      Iso19650Status.published,
    );
    setState(() {
      _revisions[idx] = rev.copyWith(
        revisionCode: nextCode,
        status: Iso19650Status.published,
      );
    });
  }

  void _restoreRevision(ProjectRevision rev) {
    final restored = rev.decodeConfig();
    _updateConfig(restored);
    _showSnack(
      '리비전 ${rev.revisionCode} (${rev.note})로 복원했습니다.',
      icon: Icons.restore_rounded,
    );
  }

  Future<void> _openVersionDialog({bool isMobile = false}) async {
    Widget buildDialog({bool asSheet = false}) => ListenableBuilder(
          listenable: _uiRevision,
          builder: (_, _) => VersionUpdateDialog(
            currentResult: _result,
            revisions: _revisions,
            initialUpdateResult: _latestUpdateCheck,
            onCommitRevision: _commitRevision,
            onRestoreRevision: _restoreRevision,
            onPromoteRevision: _promoteRevision,
            onUpdateChecked: (r) {
              if (mounted) setState(() => _latestUpdateCheck = r);
            },
            asBottomSheet: asSheet,
          ),
        );

    if (isMobile) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => buildDialog(asSheet: true),
      );
      return;
    }
    await showDialog<void>(context: context, builder: (_) => buildDialog());
  }

  Future<EnvelopeAnalysisResult> _computeEnvelope() {
    final cfg = _result.config;
    if (!widget.backgroundAnalysis) {
      return SynchronousFuture(runEnvelopeAnalysis(cfg));
    }
    return compute(runEnvelopeAnalysis, cfg);
  }

  Future<void> _exportCommercialPdfReport() async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      var env = _envelopeResult;
      if (env == null) {
        env = await _computeEnvelope();
        if (!mounted) return;
        setState(() => _envelopeResult = env);
        _refreshAnalytics();
      }
      final pdfBytes = CommercialPdfReportGenerator.generateReportBytes(
        result: _result,
        objectAssessments: _objectAssessments,
        plainReport: _plainReport,
        plateResult: _plateResult,
        modalResult: _modalResult,
        envelopeResult: env,
        movingPathResult: _movingPathResult,
        openings: _slabOpenings,
      );
      final fileName =
          'BIM_StressSim_Safety_Report_v${AppVersionInfo.currentVersion}_${DateTime.now().millisecondsSinceEpoch % 100000}.pdf';
      final savedPath = await saveBinaryFileNative(fileName, pdfBytes);
      if (savedPath != null) {
        await shareOrOpenExportedFile(savedPath, mimeType: 'application/pdf');
      }
      _showSnack(
        savedPath != null
            ? 'A4 정식 PDF 구조검토서 발급 완료 (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB): $savedPath'
            : 'PDF 생성 완료 (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB · 웹에서는 데스크톱/모바일 앱에서 저장)',
        icon: Icons.picture_as_pdf_rounded,
        color: AppColors.successText,
      );
    } catch (e) {
      _showSnack(
        'PDF 보고서 생성에 실패했습니다: $e',
        icon: Icons.error_outline_rounded,
        color: AppColors.dangerText,
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  void _movePrimaryObjectNearColumn() {
    if (_config.placedObjects.isEmpty) return;
    final primary = _config.placedObjects.first;
    final colPos = ObjectPlacementAnalyzer.nearestColumnPosition(
      _config,
      primary.xM,
      primary.yM,
      primary.widthM,
      primary.depthM,
    );
    final updated = _config.placedObjects
        .map(
          (o) => o.id == primary.id
              ? o.copyWith(xM: colPos.$1, yM: colPos.$2)
              : o,
        )
        .toList();
    _updateConfig(_config.copyWith(placedObjects: updated));
    _showSnack(
      '장비를 가장 가까운 기둥 옆 안전 위치로 이동했습니다.',
      icon: Icons.open_with_rounded,
    );
  }

  void _addSpreaderPlateToPrimary() {
    if (_config.placedObjects.isEmpty) return;
    final primary = _config.placedObjects.first;
    final updated = _config.placedObjects
        .map(
          (o) => o.id == primary.id
              ? o.copyWith(
                  widthM: (o.widthM + 0.6).clamp(0.4, _config.totalWidthX),
                  depthM: (o.depthM + 0.6).clamp(0.4, _config.totalDepthY),
                )
              : o,
        )
        .toList();
    _updateConfig(_config.copyWith(placedObjects: updated));
    _showSnack(
      '장비 하부에 +60cm 하중분산 강판을 적용해 바닥 뚫림 위험을 낮췄습니다.',
      icon: Icons.layers_rounded,
    );
  }

  Future<void> _runAllComboEnvelope() async {
    if (_runningEnvelope) return;
    setState(() => _runningEnvelope = true);
    try {
      final env = await _computeEnvelope();
      if (!mounted) return;
      setState(() => _envelopeResult = env);
      _refreshAnalytics();
    } catch (e) {
      _showSnack(
        '전조합 포락 해석 실패: $e',
        icon: Icons.error_outline_rounded,
        color: AppColors.dangerText,
      );
    } finally {
      if (mounted) setState(() => _runningEnvelope = false);
    }
  }

  Future<void> _runMovingPathCheck() async {
    final cfg = _result.config;
    if (cfg.placedObjects.isEmpty || _runningMovingPath) return;
    final obj = cfg.placedObjects.last;
    final req = MovingPathRequest(
      config: cfg,
      object: obj,
      waypoints: [
        const PathWaypoint(xM: 1.0, yM: 1.0, label: '화물 반입구'),
        PathWaypoint(
          xM: (obj.xM * 0.5 + 0.5).clamp(0.8, cfg.totalWidthX - 0.8),
          yM: (obj.yM * 0.5 + 0.5).clamp(0.8, cfg.totalDepthY - 0.8),
          label: '중간 이동구간',
        ),
        PathWaypoint(xM: obj.xM, yM: obj.yM, label: '최종 설치 위치'),
      ],
      openings: _slabOpenings,
      sampleSteps: 8,
    );
    setState(() => _runningMovingPath = true);
    try {
      final pathRes = widget.backgroundAnalysis
          ? await compute(runMovingPathAnalysis, req)
          : runMovingPathAnalysis(req);
      if (!mounted) return;
      setState(() => _movingPathResult = pathRes);
      _refreshAnalytics();
    } catch (e) {
      _showSnack(
        '이동경로 해석 실패: $e',
        icon: Icons.error_outline_rounded,
        color: AppColors.dangerText,
      );
    } finally {
      if (mounted) setState(() => _runningMovingPath = false);
    }
  }

  Future<void> _openCommercialLab({bool isMobile = false}) async {
    Widget buildLab(BuildContext ctx) => ListenableBuilder(
          listenable: _uiRevision,
          builder: (_, _) => CommercialEngineeringLabDialog(
            config: _config,
            currentResult: _result,
            plateResult: _plateResult,
            modalResult: _modalResult,
            envelopeResult: _envelopeResult,
            movingPathResult: _movingPathResult,
            openings: _slabOpenings,
            clearanceWarnings: _clearanceWarnings,
            calibration: _calibration,
            unitSystem: _unitSystem,
            equipmentRpm: _equipmentRpm,
            isolatedFloor: _viewOptions.floorFilter,
            sectionCutXRatio: _viewOptions.sectionCutXRatio,
            loadScaleMultiplier: _loadScaleMultiplier,
            asBottomSheet: isMobile,
            isBusy: _isBusy,
            onOpeningsChanged: (next) {
              setState(() => _slabOpenings = next);
              _refreshAnalytics();
              _persistWorkspaceQuietly();
            },
            onEquipmentRpmChanged: (rpm) {
              setState(() => _equipmentRpm = rpm);
              _refreshAnalytics();
            },
            onRunAllComboEnvelope: _runAllComboEnvelope,
            onRunMovingPathCheck: _runMovingPathCheck,
            onSelectCombo: (lc) =>
                _updateConfig(_config.copyWith(loadCombination: lc)),
            onIsolatedFloorChanged: (fl) {
              setState(() {
                _viewOptions = fl == null
                    ? _viewOptions.copyWith(clearFloorFilter: true)
                    : _viewOptions.copyWith(floorFilter: fl);
              });
              _refreshAnalytics();
            },
            onSectionCutXChanged: (ratio) {
              setState(() {
                _viewOptions = _viewOptions.copyWith(sectionCutXRatio: ratio);
              });
            },
            onLoadScaleChanged: (mult) {
              setState(() {
                _loadScaleMultiplier = mult;
                _envelopeResult = null;
                _movingPathResult = null;
              });
              _requestAnalysis(_config);
            },
            onCalibrationChanged: (cal) {
              setState(() => _calibration = cal);
            },
            onExportPdfReport: _exportCommercialPdfReport,
          ),
        );

    if (isMobile) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: buildLab,
      );
      return;
    }
    await showDialog<void>(context: context, builder: buildLab);
  }

  void _toggleUnitSystem() {
    setState(() {
      _unitSystem =
          UnitSystem.values[(_unitSystem.index + 1) % UnitSystem.values.length];
    });
    _persistWorkspaceQuietly();
  }

  void _toggleEasyMode() {
    setState(() => _easyExplainMode = !_easyExplainMode);
    _persistWorkspaceQuietly();
  }

  void _cycleTheme() {
    AppThemeController.cycle();
    _persistWorkspaceQuietly();
    _showSnack(
      '테마: ${AppThemeController.label(AppThemeController.mode.value)} 모드',
      icon: AppThemeController.icon(AppThemeController.mode.value),
    );
  }

  void _toggleLeftPanel() => setState(() => _showLeftPanel = !_showLeftPanel);
  void _toggleRightPanel() =>
      setState(() => _showRightPanel = !_showRightPanel);

  String get _unitShortLabel => switch (_unitSystem) {
        UnitSystem.si => 'SI',
        UnitSystem.metricTonf => 'tonf',
        _ => 'US',
      };

  Future<void> _showShortcutHelp() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => const _ShortcutHelpDialog(),
    );
  }

  Widget? _buildPlainLanguageBanner({bool isMobile = false}) {
    if (!_easyExplainMode) return null;
    return PlainLanguageGuidePanel(
      report: _plainReport,
      primaryAssessment:
          _objectAssessments.isNotEmpty ? _objectAssessments.first : null,
      unitSystem: _unitSystem,
      onMoveNearColumn:
          _config.placedObjects.isNotEmpty ? _movePrimaryObjectNearColumn : null,
      onAddSpreaderPlate:
          _config.placedObjects.isNotEmpty ? _addSpreaderPlateToPrimary : null,
      onExportPdfReport: _exportCommercialPdfReport,
      onOpenEngineeringLab: () => _openCommercialLab(isMobile: isMobile),
      exportingPdf: _exportingPdf,
      initiallyExpanded: false,
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= _Breakpoints.desktop;
    final isTablet = width >= _Breakpoints.tablet && !isDesktop;
    final isMobile = !isDesktop && !isTablet;
    final hideChrome = isMobile && _mobileImmersive3D && _mobileTab == 0;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): _redo,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true):
            _toggleLeftPanel,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true, alt: true):
            _toggleRightPanel,
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () =>
            _openCommercialLab(isMobile: isMobile),
        const SingleActivator(LogicalKeyboardKey.keyP, control: true):
            _exportCommercialPdfReport,
        const SingleActivator(
          LogicalKeyboardKey.keyL,
          control: true,
          shift: true,
        ): _cycleTheme,
        const SingleActivator(
          LogicalKeyboardKey.keyU,
          control: true,
          shift: true,
        ): _toggleUnitSystem,
        const SingleActivator(LogicalKeyboardKey.f1): _showShortcutHelp,
        const SingleActivator(LogicalKeyboardKey.slash, control: true):
            _showShortcutHelp,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: hideChrome ? null : _buildAppBar(isDesktop, isTablet),
          endDrawer: isTablet
              ? Drawer(
                  width: 360,
                  child: SafeArea(child: _buildResultsPanel()),
                )
              : null,
          body: isDesktop
              ? _buildDesktopBody()
              : isTablet
                  ? _buildTabletBody()
                  : _buildMobileBody(),
          floatingActionButton: (isMobile && _mobileTab == 0 && !hideChrome)
              ? FloatingActionButton(
                  heroTag: 'mobileQuickFieldFab',
                  tooltip: '현장 빠른 작업',
                  onPressed: _openMobileQuickFieldSheet,
                  child: const Icon(Icons.bolt_rounded, size: 24),
                )
              : null,
          bottomNavigationBar:
              (isMobile && !hideChrome) ? _buildMobileNavigationBar() : null,
        ),
      ),
    );
  }

  Widget _buildResultsPanel() {
    return AnalysisResultsPanel(
      result: _result,
      selectedMemberId: _selectedMemberId,
      baseline: _baseline,
      onCaptureBaseline: _captureBaseline,
      onClearBaseline: () => setState(() => _baseline = null),
      onSelectMember: (id) => setState(() => _selectedMemberId = id),
      plainLanguageBanner: _buildPlainLanguageBanner(),
      onExportPdfReport: _exportCommercialPdfReport,
    );
  }

  Widget _buildViewport({bool mobile = false}) {
    return StructuralViewport3D(
      result: _result,
      options: _viewOptions,
      selectedMemberId: _selectedMemberId,
      onSelectMember: (id) => setState(() => _selectedMemberId = id),
      onOptionsChanged: (o) => setState(() => _viewOptions = o),
      onMemberOverrideChanged: _handleMemberOverride,
      onQuickLoadComboChanged: mobile
          ? (lc) => _updateConfig(_config.copyWith(loadCombination: lc))
          : null,
      onOpenMemberSheet: mobile ? () => _openMobileMemberSheet() : null,
      immersiveMode: mobile && _mobileImmersive3D,
      onToggleImmersiveMode: mobile
          ? () {
              HapticFeedback.lightImpact();
              setState(() => _mobileImmersive3D = !_mobileImmersive3D);
            }
          : null,
      openings: _slabOpenings,
      movingPathResult: _movingPathResult,
      isAnalyzing: _analysisInFlight,
    );
  }

  Widget _buildMobileNavigationBar() {
    final overstressed = _result.qaQc.overstressedMemberCount;
    final warnings = _result.qaQc.warningMemberCount;
    final pointLoadsCount = _config.pointLoads.length;
    final placedObjectsCount = _config.placedObjects.length;

    Widget badged(IconData icon, int count, Color color) => Badge(
          isLabelVisible: count > 0,
          backgroundColor: color,
          label: Text('$count'),
          child: Icon(icon),
        );

    final qaColor = overstressed > 0 ? AppColors.danger : AppColors.warning;
    final qaCount = overstressed > 0 ? overstressed : warnings;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: NavigationBar(
        selectedIndex: _mobileTab,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() {
            _mobileTab = i;
            if (i != 0) _mobileImmersive3D = false;
          });
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.view_in_ar_outlined),
            selectedIcon: Icon(Icons.view_in_ar_rounded),
            label: '3D 해석뷰',
          ),
          NavigationDestination(
            icon: badged(
              Icons.inventory_2_outlined,
              placedObjectsCount,
              AppColors.warning,
            ),
            selectedIcon: badged(
              Icons.inventory_2_rounded,
              placedObjectsCount,
              AppColors.warning,
            ),
            label: '사물·도면',
          ),
          NavigationDestination(
            icon: badged(
              Icons.tune_outlined,
              pointLoadsCount,
              AppColors.accentStrong,
            ),
            selectedIcon: badged(
              Icons.tune_rounded,
              pointLoadsCount,
              AppColors.accentStrong,
            ),
            label: '건물·하중',
          ),
          NavigationDestination(
            icon: badged(Icons.analytics_outlined, qaCount, qaColor),
            selectedIcon: badged(Icons.analytics_rounded, qaCount, qaColor),
            label: 'KDS·QA',
          ),
          const NavigationDestination(
            icon: Icon(Icons.file_download_outlined),
            selectedIcon: Icon(Icons.file_download_rounded),
            label: '내보내기',
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(bool isDesktop, bool isTablet) {
    final isMobile = !isDesktop && !isTablet;
    final statusColor = AppColors.status(_result.maxCodeRatio);
    final hasUpdate = _latestUpdateCheck?.hasUpdate == true;
    final themeMode = AppThemeController.mode.value;

    final compactButtonStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      side: BorderSide(color: AppColors.border),
      foregroundColor: AppColors.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
    const labelStyle = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700);

    Widget divider() => Container(
          width: 1,
          height: 22,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          color: AppColors.border,
        );

    final criticalPill = _result.criticalMember == null
        ? null
        : TextButton.icon(
            style: TextButton.styleFrom(
              backgroundColor: statusColor.withValues(alpha: 0.14),
              foregroundColor: statusColor,
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 8 : 10,
                vertical: 7,
              ),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
                side: BorderSide(color: statusColor.withValues(alpha: 0.45)),
              ),
            ),
            onPressed: () => _focusCriticalMember(openSheetOnMobile: isMobile),
            icon: const Icon(Icons.my_location_rounded, size: 14),
            label: Text(
              isDesktop
                  ? '최위험: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})'
                  : isTablet
                      ? '${_result.criticalMember!.tag} ${_result.maxCodeRatio.toStringAsFixed(2)}'
                      : _result.criticalMember!.tag,
              style:
                  const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          );

    final overflowMenu = PopupMenuButton<String>(
      tooltip: '더보기 (테마 · 단위 · 버전)',
      icon: const Icon(Icons.more_vert_rounded, size: 20),
      onSelected: (v) {
        switch (v) {
          case 'theme':
            _cycleTheme();
          case 'unit':
            _toggleUnitSystem();
          case 'easy':
            _toggleEasyMode();
          case 'version':
            _openVersionDialog(isMobile: isMobile);
          case 'shortcuts':
            _showShortcutHelp();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'theme',
          child: _menuRow(
            AppThemeController.icon(themeMode),
            '테마 전환 (현재: ${AppThemeController.label(themeMode)})',
          ),
        ),
        PopupMenuItem(
          value: 'unit',
          child: _menuRow(
            Icons.straighten_rounded,
            '단위계 전환 (현재: $_unitShortLabel)',
          ),
        ),
        PopupMenuItem(
          value: 'easy',
          child: _menuRow(
            Icons.lightbulb_outline_rounded,
            _easyExplainMode ? '쉬운 설명 끄기' : '쉬운 설명 켜기',
          ),
        ),
        if (!isDesktop)
          PopupMenuItem(
            value: 'version',
            child: _menuRow(
              hasUpdate
                  ? Icons.system_update_alt_rounded
                  : Icons.history_rounded,
              hasUpdate
                  ? '업데이트 v${_latestUpdateCheck!.latestVersion}'
                  : '버전 · 리비전 관리 (${_revisions.length})',
            ),
          ),
        if (!isMobile)
          PopupMenuItem(
            value: 'shortcuts',
            child: _menuRow(Icons.keyboard_rounded, '키보드 단축키 (F1)'),
          ),
      ],
    );

    return AppBar(
      toolbarHeight: isMobile ? 56 : 58,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(2),
        child: SizedBox(
          height: 2,
          child: _isBusy
              ? const LinearProgressIndicator(minHeight: 2)
              : ColoredBox(color: AppColors.border),
        ),
      ),
      titleSpacing: isMobile ? 10 : 14,
      title: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.asset(
              'assets/icon/app_icon.png',
              width: isMobile ? 28 : 32,
              height: isMobile ? 28 : 32,
              errorBuilder: (_, _, _) => Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.accentStrong.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.domain_rounded,
                  color: AppColors.accent,
                  size: 18,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isDesktop
                      ? '${AppVersionInfo.appName} v${AppVersionInfo.currentVersion}'
                      : isTablet
                          ? AppVersionInfo.appName
                          : 'BIM StressSim',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textStrong,
                    fontSize: isMobile ? 14.5 : 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.1,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  isMobile
                      ? '${_config.stories}F ${_config.material.code} • ${_config.loadCombination.label.split(':').first}'
                      : '${_config.name} • ${_config.material.code} • ${_config.baysX}×${_config.baysY} ${_config.stories}F',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (isDesktop) ...[
          IconButton(
            tooltip: '좌측 패널 접기/펼치기 (Ctrl+B)',
            visualDensity: VisualDensity.compact,
            onPressed: _toggleLeftPanel,
            isSelected: _showLeftPanel,
            icon: const Icon(Icons.vertical_split_outlined, size: 19),
            selectedIcon: Icon(
              Icons.vertical_split_rounded,
              size: 19,
              color: AppColors.accent,
            ),
          ),
          IconButton(
            tooltip: '우측 결과 패널 접기/펼치기 (Ctrl+Alt+B)',
            visualDensity: VisualDensity.compact,
            onPressed: _toggleRightPanel,
            isSelected: _showRightPanel,
            icon: const Icon(Icons.view_sidebar_outlined, size: 19),
            selectedIcon: Icon(
              Icons.view_sidebar_rounded,
              size: 19,
              color: AppColors.accent,
            ),
          ),
          divider(),
          Tooltip(
            message: '단위계 전환 (SI / 공학 tonf / US kip) · Ctrl+Shift+U',
            child: OutlinedButton(
              style: compactButtonStyle,
              onPressed: _toggleUnitSystem,
              child: Text(_unitShortLabel, style: labelStyle),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '비전문가용 쉬운 해석 가이드 표시',
            child: OutlinedButton.icon(
              style: compactButtonStyle.copyWith(
                backgroundColor: WidgetStatePropertyAll(
                  _easyExplainMode
                      ? AppColors.success.withValues(alpha: 0.14)
                      : Colors.transparent,
                ),
                side: WidgetStatePropertyAll(
                  BorderSide(
                    color:
                        _easyExplainMode ? AppColors.success : AppColors.border,
                  ),
                ),
                foregroundColor: WidgetStatePropertyAll(
                  _easyExplainMode ? AppColors.successText : AppColors.text,
                ),
              ),
              onPressed: _toggleEasyMode,
              icon: const Icon(Icons.lightbulb_outline_rounded, size: 14),
              label: Text(
                _easyExplainMode ? '쉬운 설명 ON' : '쉬운 설명',
                style: labelStyle,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        if (!isDesktop)
          IconButton(
            tooltip: '정밀해석실 (판요소·진동·포락·이동경로)',
            visualDensity: VisualDensity.compact,
            onPressed: () => _openCommercialLab(isMobile: isMobile),
            icon: Icon(
              Icons.science_outlined,
              size: 20,
              color: AppColors.accent,
            ),
          )
        else
          Tooltip(
            message: '정밀해석실 열기 (Ctrl+E)',
            child: OutlinedButton.icon(
              style: compactButtonStyle.copyWith(
                side: WidgetStatePropertyAll(
                  BorderSide(color: AppColors.accent),
                ),
                foregroundColor: WidgetStatePropertyAll(AppColors.accent),
              ),
              onPressed: () => _openCommercialLab(isMobile: false),
              icon: const Icon(Icons.science_outlined, size: 14),
              label: const Text('정밀해석실', style: labelStyle),
            ),
          ),
        if (!isMobile) divider(),
        if (!isMobile || _undoStack.isNotEmpty)
          IconButton(
            tooltip: '실행 취소 (Ctrl+Z)',
            visualDensity: VisualDensity.compact,
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded, size: 19),
          ),
        if (!isMobile || _redoStack.isNotEmpty)
          IconButton(
            tooltip: '다시 실행 (Ctrl+Y)',
            visualDensity: VisualDensity.compact,
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded, size: 19),
          ),
        if (isDesktop) ...[
          IconButton(
            tooltip:
                '테마 전환: ${AppThemeController.label(themeMode)} (Ctrl+Shift+L)',
            visualDensity: VisualDensity.compact,
            onPressed: _cycleTheme,
            icon: Icon(AppThemeController.icon(themeMode), size: 19),
          ),
          divider(),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              style: compactButtonStyle.copyWith(
                side: WidgetStatePropertyAll(
                  BorderSide(
                    color: hasUpdate ? AppColors.accent : AppColors.border,
                  ),
                ),
                foregroundColor: WidgetStatePropertyAll(
                  hasUpdate ? AppColors.accent : AppColors.text,
                ),
              ),
              onPressed: () => _openVersionDialog(isMobile: false),
              icon: Icon(
                hasUpdate
                    ? Icons.system_update_alt_rounded
                    : Icons.history_rounded,
                size: 14,
              ),
              label: Text(
                hasUpdate
                    ? '업데이트 v${_latestUpdateCheck!.latestVersion}'
                    : 'v${AppVersionInfo.currentVersion} • 리비전(${_revisions.length})',
                style: labelStyle,
              ),
            ),
          ),
        ],
        if (criticalPill != null)
          Padding(
            padding: EdgeInsets.only(right: isMobile ? 0 : 4),
            child: criticalPill,
          ),
        if (isTablet)
          Builder(
            builder: (ctx) => Padding(
              padding: const EdgeInsets.only(left: 4),
              child: IconButton.filledTonal(
                tooltip: '결과 · KDS · QA 패널',
                onPressed: () => Scaffold.of(ctx).openEndDrawer(),
                icon: const Icon(Icons.analytics_outlined, size: 19),
              ),
            ),
          ),
        overflowMenu,
        const SizedBox(width: 2),
      ],
    );
  }

  Widget _menuRow(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.textMuted),
        const SizedBox(width: 12),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
  }

  Widget _buildLeftSidebarContent() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: AppColors.panelRaised,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.inventory_2_outlined, size: 15),
                  label: Text(
                    _config.placedObjects.isEmpty
                        ? '사물·도면'
                        : '사물·도면(${_config.placedObjects.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.tune_rounded, size: 15),
                  label: Text(
                    '구조 설정',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
              selected: {_leftPanelMode},
              onSelectionChanged: (s) =>
                  setState(() => _leftPanelMode = s.first),
            ),
          ),
        ),
        Expanded(
          child: _leftPanelMode == 0
              ? ObjectBlueprintPanel(
                  config: _config,
                  result: _result,
                  blueprintImageBytes: _blueprintImageBytes,
                  blueprintFileName: _blueprintFileName,
                  onConfigChanged: _updateConfig,
                  onBlueprintImageChanged: _setBlueprintImage,
                )
              : BuildingConfigPanel(
                  config: _config,
                  viewOptions: _viewOptions,
                  onConfigChanged: _updateConfig,
                  onViewOptionsChanged: (o) => setState(() => _viewOptions = o),
                ),
        ),
      ],
    );
  }

  void _setBlueprintImage(Uint8List? bytes, String? name) {
    setState(() {
      _blueprintImageBytes = bytes;
      _blueprintFileName = name;
    });
  }

  /// Collapsible side panel. Collapsed panels are removed from the tree so they
  /// cost nothing to build or lay out.
  Widget _sidePanel({
    required bool visible,
    required double width,
    required bool leftSide,
    required Widget child,
  }) {
    final borderSide = BorderSide(color: AppColors.border);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: visible ? width : 0,
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: Border(
          right: leftSide && visible ? borderSide : BorderSide.none,
          left: !leftSide && visible ? borderSide : BorderSide.none,
        ),
      ),
      clipBehavior: Clip.hardEdge,
      child: OverflowBox(
        alignment: leftSide ? Alignment.centerRight : Alignment.centerLeft,
        minWidth: width,
        maxWidth: width,
        child: visible ? child : const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildDesktopBody() {
    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sidePanel(
                visible: _showLeftPanel,
                width: 372,
                leftSide: true,
                child: _buildLeftSidebarContent(),
              ),
              Expanded(child: _buildViewport()),
              _sidePanel(
                visible: _showRightPanel,
                width: 360,
                leftSide: false,
                child: _buildResultsPanel(),
              ),
            ],
          ),
        ),
        _buildStatusBar(),
      ],
    );
  }

  Widget _buildTabletBody() {
    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sidePanel(
                visible: _showLeftPanel,
                width: 340,
                leftSide: true,
                child: _buildLeftSidebarContent(),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: _buildViewport()),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _PanelEdgeToggle(
                          expanded: _showLeftPanel,
                          onTap: _toggleLeftPanel,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _buildStatusBar(compact: true),
      ],
    );
  }

  Widget _buildStatusBar({bool compact = false}) {
    final qa = _result.qaQc;
    final statusColor = AppColors.status(_result.maxCodeRatio);
    final busy = _isBusy;
    final textStyle = TextStyle(
      color: AppColors.textMuted,
      fontSize: 11,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget item(IconData icon, String text, {Color? color, String? tooltip}) {
      final row = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color ?? AppColors.textFaint),
          const SizedBox(width: 5),
          Text(text, style: textStyle.copyWith(color: color)),
        ],
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: tooltip == null ? row : Tooltip(message: tooltip, child: row),
      );
    }

    final saved = _lastSavedAt;
    final savedLabel = saved == null
        ? null
        : '자동 저장 ${saved.hour.toString().padLeft(2, '0')}:${saved.minute.toString().padLeft(2, '0')}';

    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: AppColors.panelRaised,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 10, right: 6),
                    child: busy
                        ? SizedBox(
                            width: 11,
                            height: 11,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: AppColors.accent,
                            ),
                          )
                        : Icon(Icons.circle, size: 9, color: statusColor),
                  ),
                  Text(
                    busy ? '해석 중…' : '해석 완료',
                    style: textStyle.copyWith(
                      color: busy ? AppColors.accent : AppColors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  item(
                    Icons.memory_rounded,
                    '${_result.solverEngineLabel} · ${_result.solveTimeMs.toStringAsFixed(1)} ms',
                    tooltip:
                        '전체 파이프라인 ${_lastPipelineMs.toStringAsFixed(1)} ms (판요소·진동·사물 임계치 포함)',
                  ),
                  if (!compact)
                    item(
                      Icons.hub_outlined,
                      '절점 ${_result.nodes.length} · 부재 ${_result.members.length} · 슬래브 ${_result.slabs.length}',
                    ),
                  item(
                    Icons.functions_rounded,
                    _config.loadCombination.label.split(':').first,
                  ),
                  item(
                    qa.overstressedMemberCount > 0
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    'NG ${qa.overstressedMemberCount} · 주의 ${qa.warningMemberCount}',
                    color: qa.overstressedMemberCount > 0
                        ? AppColors.dangerText
                        : null,
                  ),
                  if (_loadScaleMultiplier != 1.0)
                    item(
                      Icons.speed_rounded,
                      '하중 ×${_loadScaleMultiplier.toStringAsFixed(2)}',
                      color: AppColors.warning,
                    ),
                ],
              ),
            ),
          ),
          if (savedLabel != null && !compact)
            item(Icons.cloud_done_outlined, savedLabel),
          item(Icons.straighten_rounded, _unitShortLabel),
          if (!compact)
            InkWell(
              onTap: _showShortcutHelp,
              child: item(Icons.keyboard_rounded, 'F1 단축키'),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildMobileBody() {
    return IndexedStack(
      index: _mobileTab,
      children: [
        _buildViewport(mobile: true),
        ObjectBlueprintPanel(
          config: _config,
          result: _result,
          blueprintImageBytes: _blueprintImageBytes,
          blueprintFileName: _blueprintFileName,
          onConfigChanged: _updateConfig,
          onBlueprintImageChanged: _setBlueprintImage,
          onFocus3DView: () => setState(() => _mobileTab = 0),
        ),
        BuildingConfigPanel(
          config: _config,
          viewOptions: _viewOptions,
          onConfigChanged: _updateConfig,
          onViewOptionsChanged: (o) => setState(() => _viewOptions = o),
        ),
        AnalysisResultsPanel(
          result: _result,
          selectedMemberId: _selectedMemberId,
          baseline: _baseline,
          onCaptureBaseline: _captureBaseline,
          onClearBaseline: () => setState(() => _baseline = null),
          showAnalyticsOnly: true,
          plainLanguageBanner: _buildPlainLanguageBanner(isMobile: true),
          onExportPdfReport: _exportCommercialPdfReport,
          onSelectMember: (id) {
            setState(() {
              _selectedMemberId = id;
              if (id != null) _mobileTab = 0;
            });
          },
        ),
        AnalysisResultsPanel(
          result: _result,
          selectedMemberId: _selectedMemberId,
          baseline: _baseline,
          onSelectMember: (id) => setState(() => _selectedMemberId = id),
          showExportOnly: true,
          onExportPdfReport: _exportCommercialPdfReport,
        ),
      ],
    );
  }
}

class _PendingAnalysis {
  final int seq;
  final BuildingConfig rawConfig;
  final AnalysisRequest request;
  const _PendingAnalysis(this.seq, this.rawConfig, this.request);
}

/// Slim edge handle to collapse / expand the tablet side panel.
class _PanelEdgeToggle extends StatelessWidget {
  final bool expanded;
  final VoidCallback onTap;

  const _PanelEdgeToggle({required this.expanded, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.horizontal(right: Radius.circular(10));
    return Tooltip(
      message: expanded ? '패널 접기 (Ctrl+B)' : '패널 펼치기 (Ctrl+B)',
      child: Material(
        color: AppColors.glass,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: SizedBox(
            width: 18,
            height: 56,
            child: Icon(
              expanded
                  ? Icons.chevron_left_rounded
                  : Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShortcutHelpDialog extends StatelessWidget {
  const _ShortcutHelpDialog();

  static const _global = <(String, String)>[
    ('Ctrl + Z', '실행 취소'),
    ('Ctrl + Y  /  Ctrl + Shift + Z', '다시 실행'),
    ('Ctrl + B', '좌측 패널 접기/펼치기'),
    ('Ctrl + Alt + B', '우측 결과 패널 접기/펼치기'),
    ('Ctrl + E', '정밀해석실 열기'),
    ('Ctrl + P', 'A4 PDF 구조검토서 발급'),
    ('Ctrl + Shift + L', '테마 전환 (다크 · 라이트 · 시스템)'),
    ('Ctrl + Shift + U', '단위계 전환 (SI · tonf · US)'),
    ('F1  /  Ctrl + /', '단축키 도움말'),
  ];

  static const _viewport = <(String, String)>[
    ('드래그', '3D 회전'),
    ('우클릭 · 휠클릭 · Shift + 드래그', '화면 이동 (Pan)'),
    ('휠 · 핀치', '확대 / 축소'),
    ('더블클릭 · R', '카메라 리셋'),
    ('1 · 2 · 3 · 4', 'ISO · 정면 · 측면 · 평면 시점'),
    ('+  /  −', '확대 / 축소'),
    ('← → ↑ ↓', '3D 회전'),
    ('D', '변형 형상 표시 전환'),
    ('Esc', '부재 선택 해제'),
  ];

  @override
  Widget build(BuildContext context) {
    Widget section(String title, List<(String, String)> rows) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 8),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3.5),
                child: Row(
                  children: [
                    Container(
                      constraints: const BoxConstraints(minWidth: 170),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.sunken,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        r.$1,
                        style: TextStyle(
                          color: AppColors.textBright,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        r.$2,
                        style: TextStyle(color: AppColors.text, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.keyboard_rounded, size: 20),
          SizedBox(width: 10),
          Text('키보드 · 마우스 단축키'),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              section('전역', _global),
              const SizedBox(height: 16),
              section('3D 뷰포트 (뷰포트를 클릭한 뒤)', _viewport),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('닫기'),
        ),
      ],
    );
  }
}
