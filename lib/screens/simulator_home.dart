import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/auto_updater.dart';
import '../engine/engineer_handoff_packager.dart';
import '../engine/envelope_and_path_analyzer.dart';
import '../engine/fem_solver.dart';
import '../engine/file_saver.dart';
import '../engine/kreate_bridge_service.dart';
import '../engine/modal_vibration_analyzer.dart';
import '../engine/object_placement_analyzer.dart';
import '../engine/pdf_report_generator.dart';
import '../engine/plain_language_explainer.dart';
import '../engine/plate_slab_fem.dart';
import '../engine/project_store.dart';
import '../engine/stress_colormap.dart';
import '../engine/version_manager.dart';
import '../models/structural_models.dart';
import '../widgets/commercial_suite_panel.dart';
import '../widgets/config_panel.dart';
import '../widgets/easy_mode_workspace.dart';
import '../widgets/kreate_link_dialog.dart';
import '../widgets/mobile_sheets.dart';
import '../widgets/object_blueprint_panel.dart';
import '../widgets/results_panel.dart';
import '../widgets/version_update_dialog.dart';
import '../widgets/viewport_3d.dart';

class SimulatorHomeScreen extends StatefulWidget {
  final bool enableAutoUpdateCheckOnStart;

  const SimulatorHomeScreen({
    super.key,
    this.enableAutoUpdateCheckOnStart = true,
  });

  @override
  State<SimulatorHomeScreen> createState() => _SimulatorHomeScreenState();
}

class _SimulatorHomeScreenState extends State<SimulatorHomeScreen> {
  late BuildingConfig _config;
  late SimulationResult _result;
  late final ValueNotifier<SimulationResult> _resultNotifier;
  Viewport3DOptions _viewOptions = const Viewport3DOptions();
  int? _selectedMemberId;
  int _mobileTab = 0;
  int _leftPanelMode = 0; // 0: Objects & Plan, 1: Structure Config
  bool _mobileImmersive3D = false;
  bool _isEasyMode = false; // Dual-persona UI: false = Pro CAE, true = Guided Easy Mode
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
  bool _workspaceSavedOnce = false;

  late List<ObjectThresholdAssessment> _objectAssessments;
  late PlateSlabFemResult _plateResult;
  late ModalVibrationResult _modalResult;
  late PlainLanguageReport _plainReport;
  EnvelopeAnalysisResult? _envelopeResult;
  MovingPathAnalysisResult? _movingPathResult;
  List<ObjectClearanceWarning> _clearanceWarnings = const [];

  // Undo / Redo engineering state stack
  final List<BuildingConfig> _undoStack = [];
  final List<BuildingConfig> _redoStack = [];
  BaselineSnapshot? _baseline;

  // ISO 19650 Project Revision History & Auto-Updater state
  final List<ProjectRevision> _revisions = [];
  UpdateCheckResult? _latestUpdateCheck;

  // MinaryHub Kreate 3D CAD Live Bridge state
  KreateEndpoint? _kreateEndpoint;
  bool _kreateLiveWatch = false;
  Timer? _kreateWatchTimer;
  int? _lastKreateFingerprint;

  @override
  void initState() {
    super.initState();
    AppL10n.notifier.addListener(_onLanguageChanged);
    _config = BuildingPresets.rcOffice5F;
    _result = StructuralFemSolver.solve(_config);
    _resultNotifier = ValueNotifier<SimulationResult>(_result);
    _recomputeCommercialAnalytics(_config, _result);
    _revisions.add(
      ProjectRevisionManager.createRevision(
        existing: _revisions,
        result: _result,
        note: tr('Initial baseline model (RC 5F Core Wall)', '초기 기준 모델 생성 (RC 5F 코어벽)'),
        status: Iso19650Status.wip,
      ),
    );
    if (widget.enableAutoUpdateCheckOnStart) {
      _restoreWorkspaceQuietly();
      _checkUpdateQuietly();
    }
  }

  void _onLanguageChanged() {
    if (!mounted) return;
    setState(() {
      _result = StructuralFemSolver.solve(_config);
      _resultNotifier.value = _result;
      _recomputeCommercialAnalytics(_config, _result);
    });
    _persistWorkspaceQuietly();
  }

  @override
  void dispose() {
    _kreateWatchTimer?.cancel();
    AppL10n.notifier.removeListener(_onLanguageChanged);
    _resultNotifier.dispose();
    super.dispose();
  }

  void _recomputeCommercialAnalytics(
    BuildingConfig cfg,
    SimulationResult solved,
  ) {
    final targetFloor = cfg.placedObjects.isNotEmpty
        ? cfg.placedObjects.last.floor.clamp(1, cfg.stories)
        : (_viewOptions.floorFilter ?? (cfg.stories >= 3 ? 3 : 1))
            .clamp(1, cfg.stories);

    _objectAssessments = ObjectPlacementAnalyzer.evaluateAll(
      config: cfg,
      currentResult: solved,
    );
    _plateResult = PlateSlabFemSolver.solveFloorSlab(
      config: cfg,
      targetFloor: targetFloor,
      openings: _slabOpenings,
      nx: 10,
      ny: 8,
    );
    _modalResult = ModalVibrationAnalyzer.analyze(
      config: cfg,
      plateResult: _plateResult,
      equipmentOperatingRpm: _equipmentRpm,
    );
    _clearanceWarnings = EnvelopeAndPathAnalyzer.checkObjectClearances(
      cfg.placedObjects,
    );
    _plainReport = PlainLanguageExplainer.explain(
      result: solved,
      objectAssessments: _objectAssessments,
      plateResult: _plateResult,
      modalResult: _modalResult,
      envelopeResult: _envelopeResult,
      movingPathResult: _movingPathResult,
      clearanceWarnings: _clearanceWarnings,
    );
  }

  Future<void> _restoreWorkspaceQuietly() async {
    final saved = await ProjectWorkspaceStore.loadWorkspace();
    if (!mounted || saved == null) return;
    try {
      final savedLang = saved['lang'] as String?;
      if (savedLang != null) {
        AppL10n.setLang(AppLang.fromCode(savedLang));
      }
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
        final isEasyWorkspace = (saved['easyMode'] as bool?) ?? false;
        final unitIdx = ((saved['unitSystemIndex'] as num?) ?? 0).toInt();
        final restoredUnit = UnitSystem
            .values[unitIdx.clamp(0, UnitSystem.values.length - 1)];

        final solved = StructuralFemSolver.solve(restoredCfg);
        setState(() {
          _slabOpenings = restoredOpenings;
          _easyExplainMode = easyMode;
          _isEasyMode = isEasyWorkspace;
          _unitSystem = restoredUnit;
          _config = restoredCfg;
          _result = solved;
          _resultNotifier.value = solved;
          _recomputeCommercialAnalytics(restoredCfg, solved);
        });
      }
    } catch (_) {
      // Ignore corrupt workspace cache cleanly
    }
  }

  void _persistWorkspaceQuietly() {
    if (!widget.enableAutoUpdateCheckOnStart) return;
    ProjectWorkspaceStore.saveWorkspace({
      'version': AppVersionInfo.currentVersion,
      'savedAt': DateTime.now().toIso8601String(),
      'lang': AppL10n.lang.name,
      'config': _config.toJson(),
      'openings': _slabOpenings.map((o) => o.toJson()).toList(),
      'easyExplainMode': _easyExplainMode,
      'easyMode': _isEasyMode,
      'unitSystemIndex': _unitSystem.index,
    }).then((ok) {
      if (ok && mounted && !_workspaceSavedOnce) {
        setState(() => _workspaceSavedOnce = true);
      }
    });
  }

  Future<void> _checkUpdateQuietly() async {
    final res = await AutoUpdaterService.checkForUpdate();
    if (!mounted) return;
    setState(() => _latestUpdateCheck = res);
  }

  void _updateConfig(BuildingConfig next, {bool recordUndo = true}) {
    final effectiveNext = _loadScaleMultiplier == 1.0
        ? next
        : next.copyWith(
            placedObjects: next.placedObjects
                .map((o) => o.copyWith(weightKg: o.weightKg * _loadScaleMultiplier))
                .toList(),
          );
    final solved = StructuralFemSolver.solve(effectiveNext);
    setState(() {
      if (recordUndo) {
        _undoStack.add(_config);
        if (_undoStack.length > 30) _undoStack.removeAt(0);
        _redoStack.clear();
      }
      _config = next;
      _result = solved;
      _resultNotifier.value = solved;
      _envelopeResult = null;
      _movingPathResult = null;
      if (_selectedMemberId != null &&
          !solved.members.any((m) => m.id == _selectedMemberId)) {
        _selectedMemberId = null;
      }
      if (_viewOptions.floorFilter != null &&
          _viewOptions.floorFilter! > next.stories) {
        _viewOptions = _viewOptions.copyWith(clearFloorFilter: true);
      }
      _recomputeCommercialAnalytics(effectiveNext, solved);
    });
    _persistWorkspaceQuietly();
  }

  void _runExplicitAnalysis({required bool isMobile}) {
    HapticFeedback.mediumImpact();
    _updateConfig(_config, recordUndo: false);
    if (!mounted) return;
    final ratioPct = (_result.maxCodeRatio * 100).toStringAsFixed(1);
    final ms = _result.solveTimeMs.toStringAsFixed(1);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF0F1D36),
          duration: const Duration(seconds: 3),
          content: Text(
            tr(
              'Analysis complete (${ms}ms) • Safety ${_plainReport.safetyScore}/100 • Max Ratio $ratioPct%',
              '구조해석 완료 (${ms}ms) • 안전점수 ${_plainReport.safetyScore}점 • 최대 검토비 $ratioPct%',
            ),
            style: const TextStyle(
              color: Color(0xFFE2E8F0),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          action: SnackBarAction(
            label: tr('Deep Lab', '정밀해석실'),
            textColor: const Color(0xFF38BDF8),
            onPressed: () => _openCommercialLab(isMobile: isMobile),
          ),
        ),
      );
  }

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

  void _addRfiPin(RfiPinSpec pin) {
    _updateConfig(_config.copyWith(rfiPins: [..._config.rfiPins, pin]));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            '3D RFI pin added: ${pin.title} (${pin.floor}F)',
            '3D RFI 핀 등록됨: ${pin.title} (${pin.floor}F)',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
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

  Future<void> _openMobileEasyGuideSheet() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SafeArea(
        top: false,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.86,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFF0E1628),
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(
              top: BorderSide(color: Color(0xFF283B5E), width: 1.2),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF334155),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(
                    Icons.lightbulb_outline_rounded,
                    color: Color(0xFF34D399),
                    size: 19,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      tr(
                        'Plain-Language Structural Guide (${AppVersionInfo.displayVersion})',
                        '비전문가 쉬운 구조 해석 (${AppVersionInfo.displayVersion})',
                      ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: PlainLanguageGuidePanel(
                    report: _plainReport,
                    primaryAssessment: _objectAssessments.isNotEmpty
                        ? _objectAssessments.first
                        : null,
                    unitSystem: _unitSystem,
                    onMoveNearColumn: _config.placedObjects.isNotEmpty
                        ? () {
                            Navigator.of(context).pop();
                            _movePrimaryObjectNearColumn();
                          }
                        : null,
                    onAddSpreaderPlate: _config.placedObjects.isNotEmpty
                        ? () {
                            Navigator.of(context).pop();
                            _addSpreaderPlateToPrimary();
                          }
                        : null,
                    onExportPdfReport: () {
                      Navigator.of(context).pop();
                      _exportCommercialPdfReport();
                    },
                    onOpenEngineeringLab: () {
                      Navigator.of(context).pop();
                      _openCommercialLab(isMobile: true);
                    },
                    exportingPdf: _exportingPdf,
                    initiallyExpanded: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setKreateLiveWatch(bool enabled) {
    _kreateWatchTimer?.cancel();
    setState(() => _kreateLiveWatch = enabled);
    if (enabled && _kreateEndpoint != null) {
      _kreateWatchTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _pollKreateLiveWatch(),
      );
    }
  }

  Future<void> _pollKreateLiveWatch() async {
    final ep = _kreateEndpoint;
    if (!mounted || !_kreateLiveWatch || ep == null) return;
    try {
      final snap = await KreateBridgeService.fetchSceneSnapshot(ep);
      if (!mounted) return;
      if (_lastKreateFingerprint != null &&
          snap.fingerprint != _lastKreateFingerprint &&
          snap.userObjects.isNotEmpty) {
        final nextObjs = KreateBridgeService.mapKreateObjectsToPlacedObjects(
          kreateObjects: snap.objects,
          config: _config,
        );
        _updateConfig(_config.copyWith(placedObjects: nextObjs));
      }
      _lastKreateFingerprint = snap.fingerprint;
    } catch (_) {
      if (!mounted) return;
      _kreateWatchTimer?.cancel();
      setState(() {
        _kreateLiveWatch = false;
        _kreateEndpoint = null;
      });
    }
  }

  Future<void> _openKreateLinkDialog({bool isMobile = false}) async {
    if (isMobile) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => KreateLinkDialog(
          currentResult: _result,
          objectAssessments: _objectAssessments,
          initialEndpoint: _kreateEndpoint,
          initialLiveWatch: _kreateLiveWatch,
          asBottomSheet: true,
          autoScanOnOpen: widget.enableAutoUpdateCheckOnStart,
          onEndpointChanged: (ep) {
            setState(() => _kreateEndpoint = ep);
            if (ep == null && _kreateLiveWatch) {
              _setKreateLiveWatch(false);
            }
          },
          onLiveWatchChanged: _setKreateLiveWatch,
          onApplyBuildingConfig: _updateConfig,
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (_) => KreateLinkDialog(
        currentResult: _result,
        objectAssessments: _objectAssessments,
        initialEndpoint: _kreateEndpoint,
        initialLiveWatch: _kreateLiveWatch,
        autoScanOnOpen: widget.enableAutoUpdateCheckOnStart,
        onEndpointChanged: (ep) {
          setState(() => _kreateEndpoint = ep);
          if (ep == null && _kreateLiveWatch) {
            _setKreateLiveWatch(false);
          }
        },
        onLiveWatchChanged: _setKreateLiveWatch,
        onApplyBuildingConfig: _updateConfig,
      ),
    );
  }

  Future<void> _openMobileQuickFieldSheet() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MobileQuickFieldSheet(
        config: _config,
        onConfigChanged: _updateConfig,
        onCaptureBaseline: _captureBaseline,
        onCommitRevision: _commitRevision,
        onOpenEasyGuide: _openMobileEasyGuideSheet,
        onOpenEngineeringLab: () => _openCommercialLab(isMobile: true),
        onOpenKreateLink: () => _openKreateLinkDialog(isMobile: true),
        onExportPdfReport: _exportCommercialPdfReport,
        onOpenVersionDialog: () => _openVersionDialog(isMobile: true),
        onUndo: _undo,
        onRedo: _redo,
        canUndo: _undoStack.isNotEmpty,
        canRedo: _redoStack.isNotEmpty,
        hasUpdate: _latestUpdateCheck?.hasUpdate == true,
      ),
    );
  }

  void _captureBaseline() {
    setState(() {
      _baseline = BaselineSnapshot.fromResult(
        tr('Baseline (${_config.name})', '기준안 (${_config.name})'),
        _result,
      );
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Current model saved as pre-retrofit Baseline.',
            '현재 모델이 보강 전 기준안(Baseline)으로 저장되었습니다.',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Saved Revision ${rev.revisionCode} (${rev.status.code}).',
            '리비전 ${rev.revisionCode} (${rev.status.code})가 저장되었습니다.',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Restored Revision ${rev.revisionCode} (${rev.note}).',
            '리비전 ${rev.revisionCode} (${rev.note})로 복원했습니다.',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openVersionDialog({bool isMobile = false}) async {
    if (isMobile) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => VersionUpdateDialog(
          currentResult: _result,
          revisions: _revisions,
          initialUpdateResult: _latestUpdateCheck,
          onCommitRevision: _commitRevision,
          onRestoreRevision: _restoreRevision,
          onPromoteRevision: _promoteRevision,
          onUpdateChecked: (r) {
            if (mounted) setState(() => _latestUpdateCheck = r);
          },
          asBottomSheet: true,
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => VersionUpdateDialog(
        currentResult: _result,
        revisions: _revisions,
        initialUpdateResult: _latestUpdateCheck,
        onCommitRevision: _commitRevision,
        onRestoreRevision: _restoreRevision,
        onPromoteRevision: _promoteRevision,
        onUpdateChecked: (r) {
          if (mounted) setState(() => _latestUpdateCheck = r);
        },
      ),
    );
  }

  Future<void> _exportCommercialPdfReport() async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final env = _envelopeResult ??
          EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(_config);
      if (mounted && _envelopeResult == null) {
        setState(() {
          _envelopeResult = env;
          _recomputeCommercialAnalytics(_config, _result);
        });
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedPath != null
                ? tr(
                    'A4 PDF Structural Report saved (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB): $savedPath',
                    'A4 정식 PDF 구조검토서 발급 완료 (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB): $savedPath',
                  )
                : tr(
                    'PDF generated (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB • file save available on Desktop/Mobile app)',
                    'PDF 생성 완료 (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB · 웹에서는 데스크톱/모바일 앱에서 저장)',
                  ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _exportEngineerPackageZip() async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final env = _envelopeResult ??
          EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(_config);
      if (mounted && _envelopeResult == null) {
        setState(() {
          _envelopeResult = env;
          _recomputeCommercialAnalytics(_config, _result);
        });
      }
      final zipBytes = EngineerHandoffPackager.buildPackageZip(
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
          'BIM_StressSim_Engineer_Package_v${AppVersionInfo.currentVersion}_${DateTime.now().millisecondsSinceEpoch % 100000}.zip';
      final savedPath = await saveBinaryFileNative(fileName, zipBytes);
      if (savedPath != null) {
        await shareOrOpenExportedFile(savedPath, mimeType: 'application/zip');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedPath != null
                ? tr(
                    'Engineer Review Package (.zip, 5 files • ${(zipBytes.length / 1024).toStringAsFixed(1)} KB) saved: $savedPath',
                    '구조기술사 검토 패키지 (.zip, 5종 파일 • ${(zipBytes.length / 1024).toStringAsFixed(1)} KB) 발급 완료: $savedPath',
                  )
                : tr(
                    'Engineer Package (.zip, ${(zipBytes.length / 1024).toStringAsFixed(1)} KB) generated.',
                    '구조기술사 검토 패키지 (.zip, ${(zipBytes.length / 1024).toStringAsFixed(1)} KB) 생성 완료.',
                  ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  void _movePlacedObject3D(String objectId, double xM, double yM) {
    final idx = _config.placedObjects.indexWhere((o) => o.id == objectId);
    if (idx < 0) return;
    final list = List<PlacedObjectSpec>.from(_config.placedObjects);
    list[idx] = list[idx].copyWith(xM: xM, yM: yM);
    _updateConfig(_config.copyWith(placedObjects: list), recordUndo: false);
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Moved equipment to the safest spot next to the nearest column.',
            '장비를 가장 가까운 기둥 옆 안전 위치로 이동했습니다.',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Applied +60 cm steel spreader plate underneath to reduce punching shear.',
            '장비 하부에 +60cm 하중분산 강판을 적용해 바닥 뚫림 위험을 낮췄습니다.',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _runAllComboEnvelope() {
    final env = EnvelopeAndPathAnalyzer.solveAllCombosEnvelope(_config);
    setState(() {
      _envelopeResult = env;
      _recomputeCommercialAnalytics(_config, _result);
    });
  }

  void _runMovingPathCheck() {
    if (_config.placedObjects.isEmpty) return;
    final obj = _config.placedObjects.last;
    final pathRes = EnvelopeAndPathAnalyzer.analyzeMovingPath(
      config: _config,
      object: obj,
      waypoints: [
        PathWaypoint(
          xM: 1.0,
          yM: 1.0,
          label: tr('Loading Dock', '화물 반입구'),
        ),
        PathWaypoint(
          xM: (obj.xM * 0.5 + 0.5).clamp(0.8, _config.totalWidthX - 0.8),
          yM: (obj.yM * 0.5 + 0.5).clamp(0.8, _config.totalDepthY - 0.8),
          label: tr('Mid-Span Transit', '중간 이동구간'),
        ),
        PathWaypoint(
          xM: obj.xM,
          yM: obj.yM,
          label: tr('Final Install Spot', '최종 설치 위치'),
        ),
      ],
      openings: _slabOpenings,
      sampleSteps: 8,
    );
    setState(() {
      _movingPathResult = pathRes;
      _recomputeCommercialAnalytics(_config, _result);
    });
  }

  Future<void> _openCommercialLab({bool isMobile = false}) async {
    Future<void> showLab(WidgetBuilder builder) {
      if (isMobile) {
        return showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: builder,
        );
      }
      return showDialog<void>(context: context, builder: builder);
    }

    await showLab(
      (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => CommercialEngineeringLabDialog(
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
          onOpeningsChanged: (next) {
            setState(() {
              _slabOpenings = next;
              _recomputeCommercialAnalytics(_config, _result);
            });
            _persistWorkspaceQuietly();
            setModalState(() {});
          },
          onEquipmentRpmChanged: (rpm) {
            setState(() {
              _equipmentRpm = rpm;
              _recomputeCommercialAnalytics(_config, _result);
            });
            setModalState(() {});
          },
          onRunAllComboEnvelope: () {
            _runAllComboEnvelope();
            setModalState(() {});
          },
          onRunMovingPathCheck: () {
            _runMovingPathCheck();
            setModalState(() {});
          },
          onSelectCombo: (lc) {
            _updateConfig(_config.copyWith(loadCombination: lc));
            setModalState(() {});
          },
          onIsolatedFloorChanged: (fl) {
            setState(() {
              _viewOptions = fl == null
                  ? _viewOptions.copyWith(clearFloorFilter: true)
                  : _viewOptions.copyWith(floorFilter: fl);
              _recomputeCommercialAnalytics(_config, _result);
            });
            setModalState(() {});
          },
          onSectionCutXChanged: (ratio) {
            setState(() {
              _viewOptions = _viewOptions.copyWith(sectionCutXRatio: ratio);
            });
            setModalState(() {});
          },
          onLoadScaleChanged: (mult) {
            setState(() => _loadScaleMultiplier = mult);
            _updateConfig(_config, recordUndo: false);
            setModalState(() {});
          },
          onCalibrationChanged: (cal) {
            setState(() => _calibration = cal);
            setModalState(() {});
          },
          onExportPdfReport: _exportCommercialPdfReport,
          onApplyOptimizedConfig: _updateConfig,
        ),
      ),
    );
  }

  Widget _buildEasyModeBody() {
    final isMobile = MediaQuery.of(context).size.width < 760;
    return EasyModeWorkspace(
      config: _config,
      result: _result,
      objectAssessments: _objectAssessments,
      plainReport: _plainReport,
      onConfigChanged: _updateConfig,
      onSwitchToProMode: () {
        setState(() => _isEasyMode = false);
        _persistWorkspaceQuietly();
      },
      onExportPdfReport: _exportCommercialPdfReport,
      onExportEngineerPackage: _exportEngineerPackageZip,
      onRunAnalysis: () => _runExplicitAnalysis(isMobile: isMobile),
      onOpenEngineeringLab: () => _openCommercialLab(isMobile: isMobile),
      blueprintImageBytes: _blueprintImageBytes,
      blueprintFileName: _blueprintFileName,
      onBlueprintImageChanged: (bytes, name) => setState(() {
        _blueprintImageBytes = bytes;
        _blueprintFileName = name;
      }),
      embedded3DViewport: StructuralViewport3D(
        result: _result,
        options: _viewOptions,
        selectedMemberId: _selectedMemberId,
        onSelectMember: (id) => setState(() => _selectedMemberId = id),
        onOptionsChanged: (o) => setState(() => _viewOptions = o),
        onMemberOverrideChanged: _handleMemberOverride,
        onMovePlacedObject: _movePlacedObject3D,
        openings: _slabOpenings,
        movingPathResult: _movingPathResult,
        plainReport: _plainReport,
        onOpenVersionDialog: () => _openVersionDialog(isMobile: false),
      ),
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

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1060;
    final isTablet = width >= 720 && width < 1060;
    final isMobile = !isDesktop && !isTablet;
    final hideChrome =
        !_isEasyMode && isMobile && _mobileImmersive3D && _mobileTab == 0;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: const Color(0xFF0A0F1C),
          appBar: hideChrome ? null : _buildAppBar(isDesktop, isTablet),
          endDrawer: (isTablet && !_isEasyMode)
              ? Drawer(
                  width: 355,
                  backgroundColor: const Color(0xFF0D1424),
                  child: SafeArea(
                    child: AnalysisResultsPanel(
                      result: _result,
                      selectedMemberId: _selectedMemberId,
                      baseline: _baseline,
                      onCaptureBaseline: _captureBaseline,
                      onClearBaseline: () => setState(() => _baseline = null),
                      onSelectMember: (id) =>
                          setState(() => _selectedMemberId = id),
                      plainLanguageBanner: _buildPlainLanguageBanner(),
                      onExportPdfReport: _exportCommercialPdfReport,
                      onExportEngineerPackage: _exportEngineerPackageZip,
                    ),
                  ),
                )
              : null,
          body: _isEasyMode
              ? _buildEasyModeBody()
              : isDesktop
                  ? _buildDesktopBody()
                  : isTablet
                      ? _buildTabletBody()
                      : _buildMobileBody(),
          floatingActionButton:
              (!_isEasyMode && isMobile && _mobileTab == 0 && !hideChrome)
                  ? FloatingActionButton(
                      heroTag: 'mobileQuickFieldFab',
                      tooltip: tr('Quick Field Actions', '현장 빠른 작업'),
                      backgroundColor: const Color(0xFF0EA5E9),
                      foregroundColor: Colors.white,
                      elevation: 4,
                      onPressed: _openMobileQuickFieldSheet,
                      child: const Icon(Icons.bolt_rounded, size: 24),
                    )
                  : null,
          bottomNavigationBar: (!_isEasyMode && isMobile && !hideChrome)
              ? _buildMobileNavigationBar()
              : null,
        ),
      ),
    );
  }

  Widget _buildMobileNavigationBar() {
    final overstressed = _result.qaQc.overstressedMemberCount;
    final warnings = _result.qaQc.warningMemberCount;
    final pointLoadsCount = _config.pointLoads.length;
    final placedObjectsCount = _config.placedObjects.length;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0E1627),
        border: Border(top: BorderSide(color: Color(0xFF1E2D4A), width: 1)),
      ),
      child: NavigationBar(
        height: 64,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: const Color(0xFF0EA5E9).withValues(alpha: 0.25),
        selectedIndex: _mobileTab,
      onDestinationSelected: (i) {
        HapticFeedback.selectionClick();
        setState(() {
          _mobileTab = i;
          if (i != 0) _mobileImmersive3D = false;
        });
      },
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.view_in_ar_outlined),
          selectedIcon: const Icon(Icons.view_in_ar_rounded),
          label: tr('3D View', '3D 해석뷰'),
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: placedObjectsCount > 0,
            backgroundColor: const Color(0xFFF59E0B),
            label: Text('$placedObjectsCount'),
            child: const Icon(Icons.inventory_2_outlined),
          ),
          selectedIcon: Badge(
            isLabelVisible: placedObjectsCount > 0,
            backgroundColor: const Color(0xFFF59E0B),
            label: Text('$placedObjectsCount'),
            child: const Icon(Icons.inventory_2_rounded),
          ),
          label: tr('Objects', '사물·도면'),
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: pointLoadsCount > 0,
            backgroundColor: const Color(0xFF0EA5E9),
            label: Text('$pointLoadsCount'),
            child: const Icon(Icons.tune_outlined),
          ),
          selectedIcon: Badge(
            isLabelVisible: pointLoadsCount > 0,
            backgroundColor: const Color(0xFF0EA5E9),
            label: Text('$pointLoadsCount'),
            child: const Icon(Icons.tune_rounded),
          ),
          label: tr('Model', '건물·하중'),
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: overstressed > 0 || warnings > 0,
            backgroundColor: overstressed > 0
                ? const Color(0xFFEF4444)
                : const Color(0xFFF59E0B),
            label: Text(
              overstressed > 0 ? '$overstressed' : '$warnings',
            ),
            child: const Icon(Icons.analytics_outlined),
          ),
          selectedIcon: Badge(
            isLabelVisible: overstressed > 0 || warnings > 0,
            backgroundColor: overstressed > 0
                ? const Color(0xFFEF4444)
                : const Color(0xFFF59E0B),
            label: Text(
              overstressed > 0 ? '$overstressed' : '$warnings',
            ),
            child: const Icon(Icons.analytics_rounded),
          ),
          label: 'KDS·QA',
        ),
        NavigationDestination(
          icon: const Icon(Icons.file_download_outlined),
          selectedIcon: const Icon(Icons.file_download_rounded),
          label: tr('Export', '내보내기'),
        ),
      ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(bool isDesktop, bool isTablet) {
    final isMobile = !isDesktop && !isTablet;
    final statusColor = StressColormap.statusColor(_result.maxCodeRatio);
    final hasUpdate = _latestUpdateCheck?.hasUpdate == true;

    return AppBar(
      backgroundColor: const Color(0xFF0D1526),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: const Color(0xFF1E2D4A)),
      ),
      titleSpacing: isMobile ? 10 : 14,
      title: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/icon/app_icon.png',
              width: isMobile ? 28 : 30,
              height: isMobile ? 28 : 30,
              errorBuilder: (_, _, _) => Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0EA5E9).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.domain_rounded,
                  color: Color(0xFF38BDF8),
                  size: 18,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isMobile
                            ? 'BIM StressSim'
                            : '${AppVersionInfo.appName} v${AppVersionInfo.currentVersion}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isMobile ? 14 : 14.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    if (isMobile) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _openVersionDialog(isMobile: true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (hasUpdate
                                    ? const Color(0xFF0EA5E9)
                                    : const Color(0xFF1E293B))
                                .withValues(alpha: hasUpdate ? 0.26 : 0.85),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: hasUpdate
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFF334155),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (hasUpdate)
                                Container(
                                  width: 5,
                                  height: 5,
                                  margin: const EdgeInsets.only(right: 4),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF38BDF8),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              Text(
                                'v${AppVersionInfo.currentVersion}',
                                style: TextStyle(
                                  color: hasUpdate
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFFCBD5E1),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  isMobile
                      ? 'Build ${AppVersionInfo.buildNumber} • ${_config.stories}F ${_config.material.code} • ${_config.loadCombination.label.split(':').first}'
                      : '${_config.name} • ${_config.material.code} • ${_config.baysX}×${_config.baysY} ${_config.stories}F',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        // 1-Tap Language Switcher (English default <-> Korean)
        Padding(
          padding: EdgeInsets.only(right: isMobile ? 3 : 6),
          child: Tooltip(
            message: tr(
              'Switch Language (English / 한국어)',
              '언어 전환 (English / 한국어)',
            ),
            child: isMobile
                ? OutlinedButton(
                    key: const Key('languageToggleButton'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 5,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor:
                          const Color(0xFF1E293B).withValues(alpha: 0.7),
                      side: const BorderSide(
                        color: Color(0xFF38BDF8),
                        width: 0.9,
                      ),
                      foregroundColor: const Color(0xFFBAE6FD),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      AppL10n.toggle();
                    },
                    child: Text(
                      AppL10n.isEn ? 'EN' : '한',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  )
                : OutlinedButton.icon(
                    key: const Key('languageToggleButton'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor:
                          const Color(0xFF1E293B).withValues(alpha: 0.7),
                      side: const BorderSide(
                        color: Color(0xFF38BDF8),
                        width: 0.9,
                      ),
                      foregroundColor: const Color(0xFFBAE6FD),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      AppL10n.toggle();
                    },
                    icon: const Icon(Icons.translate_rounded, size: 13),
                    label: Text(
                      AppL10n.isEn ? 'EN / 한' : '한국어 / EN',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(right: isMobile ? 3 : 6),
          child: Tooltip(
            message: tr(
              'Switch Easy Mode (3-Step Guided) / Pro CAE Mode',
              '간편 모드(비전문가 3단계) / 전문가 CAE 모드 전환',
            ),
            child: OutlinedButton(
              key: const Key('experienceModeToggle'),
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 6 : 8,
                  vertical: 5,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: _isEasyMode
                    ? const Color(0xFF10B981).withValues(alpha: 0.22)
                    : const Color(0xFF162440),
                side: BorderSide(
                  color: _isEasyMode
                      ? const Color(0xFF10B981)
                      : const Color(0xFF334155),
                ),
                foregroundColor: _isEasyMode
                    ? const Color(0xFF34D399)
                    : const Color(0xFFE2E8F0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _isEasyMode = !_isEasyMode);
                _persistWorkspaceQuietly();
              },
              child: Text(
                _isEasyMode
                    ? (isMobile
                        ? tr('Easy', '간편')
                        : tr('Easy ●', '간편 ●'))
                    : (isMobile
                        ? tr('Pro', '전문')
                        : tr('Pro / Easy', '전문 / 간편')),
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        if (isDesktop)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: tr(
                'Switch Unit System (SI / Metric tonf / US kip)',
                '단위계 전환 (SI / 공학 tonf / US kip)',
              ),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: const BorderSide(color: Color(0xFF283B5E)),
                  foregroundColor: const Color(0xFF94A3B8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  setState(() {
                    _unitSystem = UnitSystem.values[
                        (_unitSystem.index + 1) % UnitSystem.values.length];
                  });
                  _persistWorkspaceQuietly();
                },
                child: Text(
                  _unitSystem == UnitSystem.si
                      ? 'SI'
                      : _unitSystem == UnitSystem.metricTonf
                          ? 'tonf'
                          : 'US',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        if (isDesktop || isTablet)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: _easyExplainMode
                    ? const Color(0xFF10B981).withValues(alpha: 0.16)
                    : Colors.transparent,
                side: BorderSide(
                  color: _easyExplainMode
                      ? const Color(0xFF10B981)
                      : const Color(0xFF283B5E),
                ),
                foregroundColor: _easyExplainMode
                    ? const Color(0xFF34D399)
                    : const Color(0xFFCBD5E1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () {
                setState(() => _easyExplainMode = !_easyExplainMode);
                _persistWorkspaceQuietly();
              },
              icon: const Icon(Icons.lightbulb_outline_rounded, size: 13.5),
              label: Text(
                _easyExplainMode
                    ? tr('Easy Guide ON', '쉬운 설명 ON')
                    : tr('Easy Guide', '쉬운 설명'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(right: isMobile ? 4 : 6),
          child: isMobile
              ? Tooltip(
                  message: tr(
                    'Run Deep Analysis (Plate FEM · Vibration · Envelope · VE)',
                    '정밀 분석 실행 (판요소·진동·포락·이동경로·VE)',
                  ),
                  child: FilledButton.icon(
                    key: const Key('mobileAnalyzeButton'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: const Color(0xFF0EA5E9),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => _openCommercialLab(isMobile: true),
                    icon: const Icon(Icons.play_arrow_rounded, size: 14),
                    label: Text(
                      tr('Analyze', '분석'),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                )
              : OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: const Color(0xFF0EA5E9).withValues(alpha: 0.18),
                    side: const BorderSide(color: Color(0xFF38BDF8)),
                    foregroundColor: const Color(0xFF7DD3FC),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () => _openCommercialLab(isMobile: false),
                  icon: const Icon(Icons.science_outlined, size: 13.5),
                  label: Text(
                    tr('Eng. Lab', '정밀해석실'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
        ),
        if (!isMobile)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              key: const Key('kreateLinkButton'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: _kreateEndpoint != null
                    ? const Color(0xFF10B981).withValues(alpha: 0.16)
                    : null,
                side: BorderSide(
                  color: _kreateEndpoint != null
                      ? const Color(0xFF10B981)
                      : const Color(0xFF2DD4BF),
                ),
                foregroundColor: _kreateEndpoint != null
                    ? const Color(0xFF34D399)
                    : const Color(0xFF2DD4BF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => _openKreateLinkDialog(isMobile: false),
              icon: const Icon(Icons.hub_rounded, size: 13.5),
              label: Text(
                _kreateEndpoint != null ? 'Kreate ●' : 'Kreate',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        if (!isMobile)
          IconButton(
            tooltip: tr('Undo', '실행 취소 (Undo)'),
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded, size: 18),
          ),
        if (!isMobile)
          IconButton(
            tooltip: tr('Redo', '다시 실행 (Redo)'),
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded, size: 18),
          ),
        if (!isMobile)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide(
                  color: hasUpdate
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF283B5E),
                ),
                foregroundColor: hasUpdate
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFFCBD5E1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => _openVersionDialog(isMobile: false),
              icon: Icon(
                hasUpdate
                    ? Icons.system_update_alt_rounded
                    : Icons.history_rounded,
                size: 13.5,
              ),
              label: Text(
                hasUpdate
                    ? tr(
                        'Update v${_latestUpdateCheck!.latestVersion}',
                        '업데이트 v${_latestUpdateCheck!.latestVersion}',
                      )
                    : tr(
                        'v${AppVersionInfo.currentVersion} • Rev(${_revisions.length})',
                        'v${AppVersionInfo.currentVersion} • 리비전(${_revisions.length})',
                      ),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        if (_result.criticalMember != null)
          Padding(
            padding: EdgeInsets.only(right: isMobile ? 6 : 8),
            child: isMobile
                ? Tooltip(
                    message: tr(
                      'Critical: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})',
                      '최위험: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})',
                    ),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: statusColor.withValues(alpha: 0.14),
                        foregroundColor: statusColor,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(
                            color: statusColor.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                      onPressed: () =>
                          _focusCriticalMember(openSheetOnMobile: true),
                      child: const Icon(Icons.my_location_rounded, size: 15),
                    ),
                  )
                : TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: statusColor.withValues(alpha: 0.14),
                      foregroundColor: statusColor,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(
                          color: statusColor.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                    onPressed: () =>
                        _focusCriticalMember(openSheetOnMobile: false),
                    icon: const Icon(Icons.my_location_rounded, size: 14),
                    label: Text(
                      tr(
                        'Critical: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})',
                        '최위험: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})',
                      ),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
          ),
        if (isTablet)
          Builder(
            builder: (ctx) => Padding(
              padding: const EdgeInsets.only(right: 10),
              child: FilledButton.tonalIcon(
                onPressed: () => Scaffold.of(ctx).openEndDrawer(),
                icon: const Icon(Icons.analytics_outlined, size: 16),
                label: Text(
                  tr('Results/QA', '결과/QA'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLiveAnalysisStrip({
    required bool isMobile,
    String? buttonKeyName,
  }) {
    final ms = _result.solveTimeMs.toStringAsFixed(1);
    final score = _plainReport.safetyScore;
    final ratioPct = (_result.maxCodeRatio * 100).toStringAsFixed(0);
    final scoreColor = score >= 80
        ? const Color(0xFF10B981)
        : score >= 60
            ? const Color(0xFFF59E0B)
            : const Color(0xFFEF4444);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: const BoxDecoration(
        color: Color(0xFF0A1426),
        border: Border(bottom: BorderSide(color: Color(0xFF1E2D4A))),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, size: 14, color: scoreColor),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Auto-Solved ✓ ($ms ms)', '자동해석 완료 ✓ ($ms ms)'),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  tr(
                    'Score $score/100 • Max $ratioPct%',
                    '안전 $score점 • 최대검토비 $ratioPct%',
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            key: buttonKeyName != null ? Key(buttonKeyName) : null,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: const Color(0xFF0EA5E9),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            onPressed: () => _runExplicitAnalysis(isMobile: isMobile),
            icon: const Icon(Icons.play_arrow_rounded, size: 14),
            label: Text(
              tr('Analyze', '분석 실행'),
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 5),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: const BorderSide(color: Color(0xFF38BDF8)),
              foregroundColor: const Color(0xFF38BDF8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            onPressed: () => _openCommercialLab(isMobile: isMobile),
            child: Text(
              tr('Lab', '정밀'),
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeftSidebarContent() {
    return Column(
      children: [
        _buildLiveAnalysisStrip(
          isMobile: false,
          buttonKeyName: 'runAnalysisButton',
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: const BoxDecoration(
            color: Color(0xFF0E172A),
            border: Border(bottom: BorderSide(color: Color(0xFF1E2D4A))),
          ),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFF0A0F1C),
                selectedBackgroundColor: const Color(0xFF0EA5E9),
                selectedForegroundColor: Colors.white,
                foregroundColor: const Color(0xFFCBD5E1),
                side: const BorderSide(color: Color(0xFF24344F)),
              ),
            segments: [
              ButtonSegment(
                value: 0,
                icon: const Icon(Icons.inventory_2_outlined, size: 14),
                label: Text(
                  _config.placedObjects.isEmpty
                      ? tr('Objects·Plan', '사물·도면')
                      : tr(
                          'Objects(${_config.placedObjects.length})',
                          '사물·도면(${_config.placedObjects.length})',
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              ButtonSegment(
                value: 1,
                icon: const Icon(Icons.tune_rounded, size: 14),
                label: Text(
                  tr('Structure', '구조 설정'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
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
                  onBlueprintImageChanged: (bytes, name) {
                    setState(() {
                      _blueprintImageBytes = bytes;
                      _blueprintFileName = name;
                    });
                  },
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

  Widget _buildDesktopBody() {
    return Row(
      children: [
        SizedBox(
          width: 365,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0C1322),
              border: Border(right: BorderSide(color: Color(0xFF1E2D4A))),
            ),
            child: _buildLeftSidebarContent(),
          ),
        ),
        Expanded(
          child: StructuralViewport3D(
            result: _result,
            options: _viewOptions,
            selectedMemberId: _selectedMemberId,
            onSelectMember: (id) => setState(() => _selectedMemberId = id),
            onOptionsChanged: (o) => setState(() => _viewOptions = o),
            onMemberOverrideChanged: _handleMemberOverride,
            onMovePlacedObject: _movePlacedObject3D,
            openings: _slabOpenings,
            movingPathResult: _movingPathResult,
            plainReport: _plainReport,
            onOpenVersionDialog: () => _openVersionDialog(isMobile: false),
          ),
        ),
        SizedBox(
          width: 350,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0C1322),
              border: Border(left: BorderSide(color: Color(0xFF1E2D4A))),
            ),
            child: AnalysisResultsPanel(
              result: _result,
              selectedMemberId: _selectedMemberId,
              baseline: _baseline,
              onCaptureBaseline: _captureBaseline,
              onClearBaseline: () => setState(() => _baseline = null),
              onSelectMember: (id) => setState(() => _selectedMemberId = id),
              plainLanguageBanner: _buildPlainLanguageBanner(isMobile: false),
              onExportPdfReport: _exportCommercialPdfReport,
              onExportEngineerPackage: _exportEngineerPackageZip,
              onOpenVersionDialog: () => _openVersionDialog(isMobile: false),
              onOpenKreateLink: () => _openKreateLinkDialog(isMobile: false),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabletBody() {
    return Row(
      children: [
        SizedBox(
          width: 335,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0C1322),
              border: Border(right: BorderSide(color: Color(0xFF1E2D4A))),
            ),
            child: _buildLeftSidebarContent(),
          ),
        ),
        Expanded(
          child: StructuralViewport3D(
            result: _result,
            options: _viewOptions,
            selectedMemberId: _selectedMemberId,
            onSelectMember: (id) => setState(() => _selectedMemberId = id),
            onOptionsChanged: (o) => setState(() => _viewOptions = o),
            onMemberOverrideChanged: _handleMemberOverride,
            onMovePlacedObject: _movePlacedObject3D,
            openings: _slabOpenings,
            movingPathResult: _movingPathResult,
            plainReport: _plainReport,
            onOpenVersionDialog: () => _openVersionDialog(isMobile: false),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileBody() {
    return IndexedStack(
      index: _mobileTab,
      children: [
        StructuralViewport3D(
          result: _result,
          options: _viewOptions,
          selectedMemberId: _selectedMemberId,
          onSelectMember: (id) => setState(() => _selectedMemberId = id),
          onOptionsChanged: (o) => setState(() => _viewOptions = o),
          onMemberOverrideChanged: _handleMemberOverride,
          onMovePlacedObject: _movePlacedObject3D,
          onQuickLoadComboChanged: (lc) =>
              _updateConfig(_config.copyWith(loadCombination: lc)),
          onOpenMemberSheet: () => _openMobileMemberSheet(),
          immersiveMode: _mobileImmersive3D,
          onToggleImmersiveMode: () {
            HapticFeedback.lightImpact();
            setState(() => _mobileImmersive3D = !_mobileImmersive3D);
          },
          openings: _slabOpenings,
          movingPathResult: _movingPathResult,
          plainReport: _plainReport,
          onOpenEasyGuide: _openMobileEasyGuideSheet,
          onOpenVersionDialog: () => _openVersionDialog(isMobile: true),
        ),
        Column(
          children: [
            _buildLiveAnalysisStrip(
              isMobile: true,
              buttonKeyName: 'mobileObjectsAnalyzeBtn',
            ),
            Expanded(
              child: ObjectBlueprintPanel(
                config: _config,
                result: _result,
                blueprintImageBytes: _blueprintImageBytes,
                blueprintFileName: _blueprintFileName,
                onConfigChanged: _updateConfig,
                onBlueprintImageChanged: (bytes, name) {
                  setState(() {
                    _blueprintImageBytes = bytes;
                    _blueprintFileName = name;
                  });
                },
                onFocus3DView: () => setState(() => _mobileTab = 0),
              ),
            ),
          ],
        ),
        Column(
          children: [
            _buildLiveAnalysisStrip(
              isMobile: true,
              buttonKeyName: 'mobileModelAnalyzeBtn',
            ),
            Expanded(
              child: BuildingConfigPanel(
                config: _config,
                viewOptions: _viewOptions,
                onConfigChanged: _updateConfig,
                onViewOptionsChanged: (o) => setState(() => _viewOptions = o),
              ),
            ),
          ],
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
          onExportEngineerPackage: _exportEngineerPackageZip,
          onOpenVersionDialog: () => _openVersionDialog(isMobile: true),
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
          onExportEngineerPackage: _exportEngineerPackageZip,
          onOpenVersionDialog: () => _openVersionDialog(isMobile: true),
          onOpenKreateLink: () => _openKreateLinkDialog(isMobile: true),
        ),
      ],
    );
  }
}
