import 'package:material_ui/material_ui.dart';

import '../engine/fem_solver.dart';
import '../engine/stress_colormap.dart';
import '../models/structural_models.dart';
import '../widgets/config_panel.dart';
import '../widgets/results_panel.dart';
import '../widgets/viewport_3d.dart';

class SimulatorHomeScreen extends StatefulWidget {
  const SimulatorHomeScreen({super.key});

  @override
  State<SimulatorHomeScreen> createState() => _SimulatorHomeScreenState();
}

class _SimulatorHomeScreenState extends State<SimulatorHomeScreen> {
  late BuildingConfig _config;
  late SimulationResult _result;
  Viewport3DOptions _viewOptions = const Viewport3DOptions();
  int? _selectedMemberId;
  int _mobileTab = 0;

  // Undo / Redo engineering state stack
  final List<BuildingConfig> _undoStack = [];
  final List<BuildingConfig> _redoStack = [];
  BaselineSnapshot? _baseline;

  @override
  void initState() {
    super.initState();
    _config = BuildingPresets.rcOffice5F;
    _result = StructuralFemSolver.solve(_config);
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
    final prev = _undoStack.removeLast();
    _redoStack.add(_config);
    _updateConfig(prev, recordUndo: false);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _undoStack.add(_config);
    _updateConfig(next, recordUndo: false);
  }

  void _handleMemberOverride(String tag, MemberOverride? ov) {
    final nextOverrides = Map<String, MemberOverride>.from(_config.memberOverrides);
    if (ov == null) {
      nextOverrides.remove(tag);
    } else {
      nextOverrides[tag] = ov;
    }
    _updateConfig(_config.copyWith(memberOverrides: nextOverrides));
  }

  void _focusCriticalMember() {
    final cm = _result.criticalMember;
    if (cm == null) return;
    setState(() {
      _selectedMemberId = cm.id;
      _mobileTab = 0;
    });
  }

  void _captureBaseline() {
    setState(() {
      _baseline = BaselineSnapshot.fromResult('기준안 (${_config.name})', _result);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('현재 모델이 보강 전 기준안(Baseline)으로 저장되었습니다.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1060;
    final isTablet = width >= 720 && width < 1060;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1C),
      appBar: _buildAppBar(isDesktop, isTablet),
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
                  onSelectMember: (id) => setState(() => _selectedMemberId = id),
                ),
              ),
            )
          : null,
      body: isDesktop
          ? _buildDesktopBody()
          : isTablet
              ? _buildTabletBody()
              : _buildMobileBody(),
      bottomNavigationBar: (!isDesktop && !isTablet)
          ? NavigationBar(
              backgroundColor: const Color(0xFF0E1627),
              indicatorColor: const Color(0xFF0EA5E9).withValues(alpha: 0.25),
              selectedIndex: _mobileTab,
              onDestinationSelected: (i) => setState(() => _mobileTab = i),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.view_in_ar_outlined),
                  selectedIcon: Icon(Icons.view_in_ar_rounded),
                  label: '3D 해석뷰',
                ),
                NavigationDestination(
                  icon: Icon(Icons.tune_outlined),
                  selectedIcon: Icon(Icons.tune_rounded),
                  label: '건물·하중',
                ),
                NavigationDestination(
                  icon: Icon(Icons.analytics_outlined),
                  selectedIcon: Icon(Icons.analytics_rounded),
                  label: 'KDS·QA',
                ),
                NavigationDestination(
                  icon: Icon(Icons.file_download_outlined),
                  selectedIcon: Icon(Icons.file_download_rounded),
                  label: '내보내기',
                ),
              ],
            )
          : null,
    );
  }

  PreferredSizeWidget _buildAppBar(bool isDesktop, bool isTablet) {
    final statusColor = StressColormap.statusColor(_result.maxCodeRatio);
    return AppBar(
      backgroundColor: const Color(0xFF0D1526),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: const Color(0xFF1E2D4A)),
      ),
      titleSpacing: 14,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF38BDF8).withValues(alpha: 0.5),
              ),
            ),
            child: const Icon(
              Icons.domain_rounded,
              color: Color(0xFF38BDF8),
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BIM StressSim 3D v3.0',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  '${_config.name} • ${_config.material.code} • ${_config.baysX}×${_config.baysY} ${_config.stories}F',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: '실행 취소 (Undo)',
          onPressed: _undoStack.isEmpty ? null : _undo,
          icon: const Icon(Icons.undo_rounded, size: 18),
        ),
        IconButton(
          tooltip: '다시 실행 (Redo)',
          onPressed: _redoStack.isEmpty ? null : _redo,
          icon: const Icon(Icons.redo_rounded, size: 18),
        ),
        if (_result.criticalMember != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: statusColor.withValues(alpha: 0.14),
                foregroundColor: statusColor,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: statusColor.withValues(alpha: 0.45)),
                ),
              ),
              onPressed: _focusCriticalMember,
              icon: const Icon(Icons.my_location_rounded, size: 15),
              label: Text(
                isDesktop || isTablet
                    ? '최위험: ${_result.criticalMember!.tag} (${_result.maxCodeRatio.toStringAsFixed(2)})'
                    : _result.criticalMember!.tag,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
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

  Widget _buildDesktopBody() {
    return Row(
      children: [
        SizedBox(
          width: 330,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0C1322),
              border: Border(right: BorderSide(color: Color(0xFF1E2D4A))),
            ),
            child: BuildingConfigPanel(
              config: _config,
              viewOptions: _viewOptions,
              onConfigChanged: _updateConfig,
              onViewOptionsChanged: (o) => setState(() => _viewOptions = o),
            ),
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
          width: 300,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0C1322),
              border: Border(right: BorderSide(color: Color(0xFF1E2D4A))),
            ),
            child: BuildingConfigPanel(
              config: _config,
              viewOptions: _viewOptions,
              onConfigChanged: _updateConfig,
              onViewOptionsChanged: (o) => setState(() => _viewOptions = o),
            ),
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
