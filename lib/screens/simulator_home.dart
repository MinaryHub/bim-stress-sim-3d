import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/auto_updater.dart';
import '../engine/fem_solver.dart';
import '../engine/stress_colormap.dart';
import '../engine/version_manager.dart';
import '../models/structural_models.dart';
import '../widgets/config_panel.dart';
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
  int _leftPanelMode = 0; // 0: 사물·도면 배치, 1: 상세 구조설정
  bool _mobileImmersive3D = false;
  Uint8List? _blueprintImageBytes;
  String? _blueprintFileName;

  // Undo / Redo engineering state stack
  final List<BuildingConfig> _undoStack = [];
  final List<BuildingConfig> _redoStack = [];
  BaselineSnapshot? _baseline;

  // ISO 19650 Project Revision History & Auto-Updater state
  final List<ProjectRevision> _revisions = [];
  UpdateCheckResult? _latestUpdateCheck;

  @override
  void initState() {
    super.initState();
    _config = BuildingPresets.rcOffice5F;
    _result = StructuralFemSolver.solve(_config);
    _resultNotifier = ValueNotifier<SimulationResult>(_result);
    _revisions.add(
      ProjectRevisionManager.createRevision(
        existing: _revisions,
        result: _result,
        note: '초기 기준 모델 생성 (RC 5F 코어벽)',
        status: Iso19650Status.wip,
      ),
    );
    if (widget.enableAutoUpdateCheckOnStart) {
      _checkUpdateQuietly();
    }
  }

  @override
  void dispose() {
    _resultNotifier.dispose();
    super.dispose();
  }

  Future<void> _checkUpdateQuietly() async {
    final res = await AutoUpdaterService.checkForUpdate();
    if (!mounted) return;
    setState(() => _latestUpdateCheck = res);
  }

  void _updateConfig(BuildingConfig next, {bool recordUndo = true}) {
    final solved = StructuralFemSolver.solve(next);
    setState(() {
      if (recordUndo) {
        _undoStack.add(_config);
        if (_undoStack.length > 30) _undoStack.removeAt(0);
        _redoStack.clear();
      }
      _config = next;
      _result = solved;
      _resultNotifier.value = solved;
      if (_selectedMemberId != null &&
          !solved.members.any((m) => m.id == _selectedMemberId)) {
        _selectedMemberId = null;
      }
      if (_viewOptions.floorFilter != null &&
          _viewOptions.floorFilter! > next.stories) {
        _viewOptions = _viewOptions.copyWith(clearFloorFilter: true);
      }
    });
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
        content: Text('3D RFI 핀 등록됨: ${pin.title} (${pin.floor}F)'),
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
      ),
    );
  }

  void _captureBaseline() {
    setState(() {
      _baseline =
          BaselineSnapshot.fromResult('기준안 (${_config.name})', _result);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('현재 모델이 보강 전 기준안(Baseline)으로 저장되었습니다.'),
        duration: Duration(seconds: 2),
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
        content: Text('리비전 ${rev.revisionCode} (${rev.status.code})가 저장되었습니다.'),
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
        content: Text('리비전 ${rev.revisionCode} (${rev.note})로 복원했습니다.'),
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

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1060;
    final isTablet = width >= 720 && width < 1060;
    final isMobile = !isDesktop && !isTablet;
    final hideChrome = isMobile && _mobileImmersive3D && _mobileTab == 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1C),
      appBar: hideChrome ? null : _buildAppBar(isDesktop, isTablet),
      endDrawer: isTablet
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
                ),
              ),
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
              backgroundColor: const Color(0xFF0EA5E9),
              foregroundColor: Colors.white,
              elevation: 4,
              onPressed: _openMobileQuickFieldSheet,
              child: const Icon(Icons.bolt_rounded, size: 24),
            )
          : null,
      bottomNavigationBar: (isMobile && !hideChrome)
          ? _buildMobileNavigationBar()
          : null,
    );
  }

  Widget _buildMobileNavigationBar() {
    final overstressed = _result.qaQc.overstressedMemberCount;
    final warnings = _result.qaQc.warningMemberCount;
    final pointLoadsCount = _config.pointLoads.length;
    final placedObjectsCount = _config.placedObjects.length;

    return NavigationBar(
      backgroundColor: const Color(0xFF0E1627),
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
        const NavigationDestination(
          icon: Icon(Icons.view_in_ar_outlined),
          selectedIcon: Icon(Icons.view_in_ar_rounded),
          label: '3D 해석뷰',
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
          label: '사물·도면',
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
          label: '건물·하중',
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
        const NavigationDestination(
          icon: Icon(Icons.file_download_outlined),
          selectedIcon: Icon(Icons.file_download_rounded),
          label: '내보내기',
        ),
      ],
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
                Text(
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
                Text(
                  isMobile
                      ? '${_config.stories}F ${_config.material.code} • ${_config.loadCombination.label.split(':').first}'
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
        if (!isMobile || _undoStack.isNotEmpty)
          IconButton(
            tooltip: '실행 취소 (Undo)',
            visualDensity:
                isMobile ? VisualDensity.compact : VisualDensity.standard,
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded, size: 18),
          ),
        if (!isMobile || _redoStack.isNotEmpty)
          IconButton(
            tooltip: '다시 실행 (Redo)',
            visualDensity:
                isMobile ? VisualDensity.compact : VisualDensity.standard,
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded, size: 18),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 7 : 8,
                vertical: 5,
              ),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              side: BorderSide(
                color: hasUpdate
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF283B5E),
              ),
              foregroundColor:
                  hasUpdate ? const Color(0xFF38BDF8) : const Color(0xFFCBD5E1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => _openVersionDialog(isMobile: isMobile),
            icon: Icon(
              hasUpdate
                  ? Icons.system_update_alt_rounded
                  : Icons.history_rounded,
              size: 13.5,
            ),
            label: Text(
              isDesktop || isTablet
                  ? (hasUpdate
                      ? '업데이트 v${_latestUpdateCheck!.latestVersion}'
                      : 'v${AppVersionInfo.currentVersion} • 리비전(${_revisions.length})')
                  : 'v${AppVersionInfo.currentVersion}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (_result.criticalMember != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: statusColor.withValues(alpha: 0.14),
                foregroundColor: statusColor,
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 8 : 10,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: statusColor.withValues(alpha: 0.45)),
                ),
              ),
              onPressed: () =>
                  _focusCriticalMember(openSheetOnMobile: isMobile),
              icon: const Icon(Icons.my_location_rounded, size: 14),
              label: Text(
                isDesktop || isTablet
                    ? '최위험: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})'
                    : _result.criticalMember!.tag,
                style:
                    const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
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
                label: const Text('결과/QA', style: TextStyle(fontSize: 12)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLeftSidebarContent() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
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
                      ? '사물·도면'
                      : '사물·도면(${_config.placedObjects.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              const ButtonSegment(
                value: 1,
                icon: Icon(Icons.tune_rounded, size: 14),
                label: Text(
                  '구조 설정',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5),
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
          ),
        ),
        SizedBox(
          width: 345,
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
          onQuickLoadComboChanged: (lc) =>
              _updateConfig(_config.copyWith(loadCombination: lc)),
          onOpenMemberSheet: () => _openMobileMemberSheet(),
          immersiveMode: _mobileImmersive3D,
          onToggleImmersiveMode: () {
            HapticFeedback.lightImpact();
            setState(() => _mobileImmersive3D = !_mobileImmersive3D);
          },
        ),
        ObjectBlueprintPanel(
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
        ),
      ],
    );
  }
}
