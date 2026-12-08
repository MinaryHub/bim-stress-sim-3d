import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/file_saver.dart';
import '../engine/glb_stress_exporter.dart';
import '../engine/kreate_bridge_service.dart';
import '../models/structural_models.dart';

/// Bidirectional Kreate 3D CAD Live Bridge & `.glb` Stress Co-Design Dialog / Mobile BottomSheet.
class KreateLinkDialog extends StatefulWidget {
  final SimulationResult currentResult;
  final List<ObjectThresholdAssessment> objectAssessments;
  final KreateEndpoint? initialEndpoint;
  final bool initialLiveWatch;
  final ValueChanged<KreateEndpoint?> onEndpointChanged;
  final ValueChanged<bool> onLiveWatchChanged;
  final ValueChanged<BuildingConfig> onApplyBuildingConfig;
  final bool asBottomSheet;
  final bool autoScanOnOpen;

  const KreateLinkDialog({
    super.key,
    required this.currentResult,
    required this.objectAssessments,
    required this.initialEndpoint,
    required this.initialLiveWatch,
    required this.onEndpointChanged,
    required this.onLiveWatchChanged,
    required this.onApplyBuildingConfig,
    this.asBottomSheet = false,
    this.autoScanOnOpen = true,
  });

  @override
  State<KreateLinkDialog> createState() => _KreateLinkDialogState();
}

class _KreateLinkDialogState extends State<KreateLinkDialog> {
  KreateEndpoint? _endpoint;
  KreateSceneSnapshot? _snapshot;
  bool _scanning = false;
  bool _busy = false;
  bool _liveWatch = false;
  bool _onlySelected = false;
  bool _pushDeformed = false;
  bool _pushSlabs = true;
  bool _showManualConnect = false;
  String? _statusMessage;
  bool _statusIsError = false;

  final _hostCtrl = TextEditingController(text: '127.0.0.1');
  final _portCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _endpoint = widget.initialEndpoint;
    _liveWatch = widget.initialLiveWatch;
    if (_endpoint != null) {
      _refreshScene();
    } else if (widget.autoScanOnOpen) {
      _scanForKreate();
    }
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanForKreate() async {
    setState(() {
      _scanning = true;
      _statusMessage = null;
    });
    final ep = await KreateBridgeService.discoverKreate();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _endpoint = ep;
    });
    widget.onEndpointChanged(ep);
    if (ep != null) {
      await _refreshScene();
    }
  }

  Future<void> _connectManual() async {
    final host = _hostCtrl.text.trim().isEmpty ? '127.0.0.1' : _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim());
    final token = _tokenCtrl.text.trim();
    if (port == null || port <= 0 || token.isEmpty) {
      _setStatus(
        tr(
          'Enter a valid port number and bridge token from Kreate bridge.json.',
          'Kreate bridge.json의 포트 번호와 토큰을 입력하세요.',
        ),
        isError: true,
      );
      return;
    }

    setState(() => _scanning = true);
    final ep = KreateEndpoint(
      host: host,
      port: port,
      token: token,
      sourceFile: 'manual',
    );
    try {
      final snap = await KreateBridgeService.fetchSceneSnapshot(ep);
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _endpoint = ep;
        _snapshot = snap;
        _showManualConnect = false;
      });
      widget.onEndpointChanged(ep);
      _setStatus(
        tr(
          'Connected to Kreate ($host:$port) • ${snap.userObjects.length} mesh object(s)',
          'Kreate 연결 완료 ($host:$port) • 메시 ${snap.userObjects.length}개',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanning = false);
      _setStatus(e.toString(), isError: true);
    }
  }

  Future<void> _refreshScene() async {
    final ep = _endpoint;
    if (ep == null) return;
    setState(() => _busy = true);
    try {
      final snap = await KreateBridgeService.fetchSceneSnapshot(ep);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _snapshot = snap;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _endpoint = null;
        _snapshot = null;
      });
      widget.onEndpointChanged(null);
      _setStatus(e.toString(), isError: true);
    }
  }

  Future<void> _runAction(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final msg = await action();
      if (!mounted) return;
      setState(() => _busy = false);
      _setStatus(msg);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _setStatus(e.toString(), isError: true);
    }
  }

  void _setStatus(String message, {bool isError = false}) {
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<void> _saveStandaloneGlb() async {
    await _runAction(() async {
      final bytes = GlbStressExporter.buildGlbBytes(
        result: widget.currentResult,
        deformed: _pushDeformed,
        deformationScale: 60.0,
        includeSlabs: _pushSlabs,
      );
      final suffix = _pushDeformed ? 'deformed' : 'stress';
      final fileName =
          'BIM_StressSim_Kreate_${suffix}_${DateTime.now().millisecondsSinceEpoch % 100000}.glb';
      final savedPath = await saveBinaryFileNative(fileName, bytes);
      if (savedPath == null) {
        throw Exception(
          tr('Could not save .glb file on this platform.', '현재 플랫폼에서 .glb 파일을 저장할 수 없습니다.'),
        );
      }
      return tr(
        'Saved 3D Stress .glb (${(bytes.length / 1024).toStringAsFixed(1)} KB): $savedPath',
        '3D 응력 .glb 저장 완료 (${(bytes.length / 1024).toStringAsFixed(1)} KB): $savedPath',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final sz = MediaQuery.of(context).size;
    final ep = _endpoint;
    final connected = ep != null;
    final userObjs = _snapshot?.userObjects ?? const <KreateObjectSummary>[];

    final body = Column(
      children: [
        if (widget.asBottomSheet)
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF334155),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        // Header
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF131E35),
            borderRadius: widget.asBottomSheet
                ? BorderRadius.zero
                : const BorderRadius.vertical(top: Radius.circular(14)),
            border: const Border(bottom: BorderSide(color: Color(0xFF24344F))),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: (connected
                          ? const Color(0xFF10B981)
                          : const Color(0xFF38BDF8))
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.hub_rounded,
                  color: connected
                      ? const Color(0xFF10B981)
                      : const Color(0xFF38BDF8),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Kreate 3D CAD Live Link', 'Kreate 3D CAD 실시간 연동'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      tr(
                        'MinaryHub Kreate bridge.json bidirectional sync & KDS 41 .glb export',
                        'MinaryHub Kreate bridge.json 양방향 브리지 · KDS 41 응력 .glb 전송',
                      ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // 1. Connection Status Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: connected
                        ? const Color(0xFF10B981).withValues(alpha: 0.55)
                        : const Color(0xFF24344F),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: connected
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            connected
                                ? tr(
                                    'Kreate Connected: ${ep.displayLabel}',
                                    'Kreate 연결됨: ${ep.displayLabel}',
                                  )
                                : tr(
                                    'Kreate Not Detected (bridge.json)',
                                    '실행 중인 Kreate 미감지 (bridge.json)',
                                  ),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _scanning ? null : _scanForKreate,
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          icon: _scanning
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh_rounded, size: 14),
                          label: Text(
                            tr('Scan', '재탐색'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      connected
                          ? tr(
                              'Live bridge active (${ep.sourceFile}). Push KDS 41 stress .glb or pull Kreate 3D parts in 1 click.',
                              '실시간 브리지 활성 (${ep.sourceFile}). KDS 41 응력 .glb 전송과 Kreate 3D 부품 가져오기를 원클릭으로 실행할 수 있습니다.',
                            )
                          : tr(
                              'Launch MinaryHub Kreate on this computer and tap [Scan], or export a standalone 3D stress .glb file below.',
                              '이 PC에서 MinaryHub Kreate를 실행한 뒤 [재탐색]을 누르거나, 아래에서 독립 3D 응력 .glb 파일로 저장해 Kreate에서 바로 열 수 있습니다.',
                            ),
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () => setState(
                            () => _showManualConnect = !_showManualConnect,
                          ),
                          icon: Icon(
                            _showManualConnect
                                ? Icons.expand_less_rounded
                                : Icons.settings_ethernet_rounded,
                            size: 15,
                          ),
                          label: Text(
                            tr('Manual Host / Port / Token', '수동 호스트·포트·토큰 연결'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        if (connected)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tr('Live Watch (2s)', '자동 동기화 (2초)'),
                                style: const TextStyle(
                                  color: Color(0xFF7DD3FC),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Switch(
                                value: _liveWatch,
                                activeThumbColor: const Color(0xFF10B981),
                                onChanged: (v) {
                                  setState(() => _liveWatch = v);
                                  widget.onLiveWatchChanged(v);
                                },
                              ),
                            ],
                          ),
                      ],
                    ),
                    if (_showManualConnect) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _hostCtrl,
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                              decoration: InputDecoration(
                                labelText: tr('Host', '호스트'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                              decoration: InputDecoration(
                                labelText: tr('Port', '포트'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _tokenCtrl,
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                              decoration: InputDecoration(
                                labelText: tr('Bridge Token (hex)', '브리지 토큰 (hex)'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _scanning ? null : _connectManual,
                            child: Text(
                              tr('Connect', '연결'),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Push to Kreate (BIM StressSim 3D -> Kreate)
              _sectionCard(
                title: tr(
                  'BIM StressSim 3D → Kreate (Push 3D Stress & Pins)',
                  'BIM StressSim 3D → Kreate (3D 응력·마커 전송)',
                ),
                icon: Icons.upload_rounded,
                accent: const Color(0xFF38BDF8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilterChip(
                          label: Text(
                            tr('Deformed Shape (60x)', '변형 형상 적용 (60x)'),
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: _pushDeformed,
                          onSelected: (v) => setState(() => _pushDeformed = v),
                        ),
                        FilterChip(
                          label: Text(
                            tr('Include Floor Slabs', '바닥 슬래브 포함'),
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: _pushSlabs,
                          onSelected: (v) => setState(() => _pushSlabs = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: (!connected || _busy)
                              ? null
                              : () => _runAction(() async {
                                    final (path, _) =
                                        await KreateBridgeService.pushStressGlbToKreate(
                                      ep: ep,
                                      result: widget.currentResult,
                                      deformed: _pushDeformed,
                                      includeSlabs: _pushSlabs,
                                    );
                                    return tr(
                                      'Imported KDS 41 Stress .glb into Kreate ($path)',
                                      'KDS 41 3D 응력 .glb를 Kreate 뷰포트로 전송 완료 ($path)',
                                    );
                                  }),
                          icon: const Icon(Icons.view_in_ar_rounded, size: 15),
                          label: Text(
                            tr('Push Stress .glb', '응력 .glb 전송'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: (!connected || _busy)
                              ? null
                              : () => _runAction(() async {
                                    await KreateBridgeService.pushParametricBuildingFrame(
                                      ep: ep,
                                      result: widget.currentResult,
                                    );
                                    return tr(
                                      'Built ${widget.currentResult.members.length} editable CAD members in Kreate.',
                                      '편집 가능한 CAD 구조 부재 ${widget.currentResult.members.length}개를 Kreate에 생성했습니다.',
                                    );
                                  }),
                          icon: const Icon(Icons.architecture_rounded, size: 15),
                          label: Text(
                            tr('Push Editable CAD Frame', '편집용 CAD 골조 생성'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: (!connected || _busy)
                              ? null
                              : () => _runAction(() async {
                                    await KreateBridgeService.pushCriticalHotspotMarkers(
                                      ep: ep,
                                      result: widget.currentResult,
                                      objectAssessments: widget.objectAssessments,
                                    );
                                    final crit = widget.currentResult.criticalMember;
                                    return tr(
                                      'Dropped critical hotspot pin (${crit?.tag ?? '-'}) in Kreate.',
                                      '최대 위험부재(${crit?.tag ?? '-'}) 3D 핫스팟 핀을 Kreate에 배치했습니다.',
                                    );
                                  }),
                          icon: const Icon(Icons.push_pin_rounded, size: 15),
                          label: Text(
                            tr('Drop Hotspot Pins', '위험지점 3D 핀'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: (!connected || _busy)
                              ? null
                              : () => _runAction(() async {
                                    await KreateBridgeService.kreateUndo(ep);
                                    return tr('Kreate Undo executed.', 'Kreate 실행 취소(Undo) 완료');
                                  }),
                          icon: const Icon(Icons.undo_rounded, size: 14),
                          label: Text(
                            tr('Kreate Undo', 'Kreate Undo'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: (!connected || _busy)
                              ? null
                              : () => _runAction(() async {
                                    await KreateBridgeService.kreateRedo(ep);
                                    return tr('Kreate Redo executed.', 'Kreate 다시 실행(Redo) 완료');
                                  }),
                          icon: const Icon(Icons.redo_rounded, size: 14),
                          label: Text(
                            tr('Kreate Redo', 'Kreate Redo'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 18, color: Color(0xFF24344F)),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _saveStandaloneGlb,
                        icon: const Icon(Icons.save_alt_rounded, size: 15),
                        label: Text(
                          tr(
                            'Save Standalone Stress .glb File (Open in Kreate / Blender)',
                            '독립 3D 응력 .glb 파일 저장 (Kreate / Blender 열기용)',
                          ),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. Pull from Kreate (Kreate -> BIM StressSim 3D)
              _sectionCard(
                title: tr(
                  'Kreate → BIM StressSim 3D (Pull 3D Models & Envelope)',
                  'Kreate → BIM StressSim 3D (3D 모델·형상 가져오기)',
                ),
                icon: Icons.download_rounded,
                accent: const Color(0xFF10B981),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            connected
                                ? tr(
                                    'Open Kreate meshes: ${userObjs.length} object(s)',
                                    '열린 Kreate 메시 객체: ${userObjs.length}개',
                                  )
                                : tr(
                                    'Connect to a running Kreate window to inspect scene objects.',
                                    '실행 중인 Kreate에 연결하면 현재 씬의 3D 객체 목록이 표시됩니다.',
                                  ),
                            style: const TextStyle(
                              color: Color(0xFFCBD5E1),
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        if (connected)
                          TextButton.icon(
                            onPressed: _busy ? null : _refreshScene,
                            icon: const Icon(Icons.sync_rounded, size: 14),
                            label: Text(
                              tr('Refresh', '새로고침'),
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                    if (userObjs.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 140),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0C1322),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF1F2F4D)),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(6),
                          itemCount: userObjs.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 6, color: Color(0xFF1E293B)),
                          itemBuilder: (_, idx) {
                            final o = userObjs[idx];
                            return Row(
                              children: [
                                Icon(
                                  o.selected
                                      ? Icons.check_box_rounded
                                      : Icons.view_in_ar_outlined,
                                  size: 14,
                                  color: o.selected
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF64748B),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    o.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${o.widthM.toStringAsFixed(1)}×${o.depthM.toStringAsFixed(1)}×${o.heightM.toStringAsFixed(1)}m',
                                  style: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Checkbox(
                          value: _onlySelected,
                          onChanged: (v) =>
                              setState(() => _onlySelected = v ?? false),
                          visualDensity: VisualDensity.compact,
                        ),
                        Expanded(
                          child: Text(
                            tr(
                              'Import selected Kreate objects only',
                              'Kreate에서 선택한 객체만 가져오기',
                            ),
                            style: const TextStyle(
                              color: Color(0xFFCBD5E1),
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: (!connected || _busy || userObjs.isEmpty)
                              ? null
                              : () => _runAction(() async {
                                    final snap =
                                        await KreateBridgeService.fetchSceneSnapshot(ep);
                                    final objs = KreateBridgeService
                                        .mapKreateObjectsToPlacedObjects(
                                      kreateObjects: snap.objects,
                                      config: widget.currentResult.config,
                                      onlySelected: _onlySelected,
                                    );
                                    widget.onApplyBuildingConfig(
                                      widget.currentResult.config
                                          .copyWith(placedObjects: objs),
                                    );
                                    return tr(
                                      'Imported ${objs.length} Kreate object(s) onto building floors & solved KDS 41.',
                                      'Kreate 객체 ${objs.length}개를 건물 층에 배치하고 KDS 41 재해석을 완료했습니다.',
                                    );
                                  }),
                          icon: const Icon(Icons.inventory_2_outlined, size: 15),
                          label: Text(
                            tr('Import as Floor Objects', '층별 사물/장비로 가져오기'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: (!connected || _busy || userObjs.isEmpty)
                              ? null
                              : () => _runAction(() async {
                                    final snap =
                                        await KreateBridgeService.fetchSceneSnapshot(ep);
                                    final nextCfg = KreateBridgeService
                                        .fitBuildingEnvelopeFromKreate(
                                      kreateObjects: snap.objects,
                                      fallback: widget.currentResult.config,
                                    );
                                    widget.onApplyBuildingConfig(nextCfg);
                                    return tr(
                                      'Fitted building envelope (${nextCfg.stories}F, ${nextCfg.baysX}×${nextCfg.baysY} bays) from Kreate.',
                                      'Kreate 씬 외곽 치수에 맞춰 건물 골조(${nextCfg.stories}F, ${nextCfg.baysX}×${nextCfg.baysY}경간)를 동기화했습니다.',
                                    );
                                  }),
                          icon: const Icon(Icons.fit_screen_rounded, size: 15),
                          label: Text(
                            tr('Fit Building Envelope', '건물 외곽 치수 동기화'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (_statusIsError
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF10B981))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (_statusIsError
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF10B981))
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: _statusIsError
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFA7F3D0),
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    if (widget.asBottomSheet) {
      return SafeArea(
        top: false,
        child: Container(
          height: sz.height * 0.85,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(color: Color(0xFF283B5E), width: 1.2),
            ),
          ),
          child: body,
        ),
      );
    }

    return Dialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF24344F)),
      ),
      child: SizedBox(
        width: math.min(620.0, sz.width * 0.94),
        height: math.min(640.0, sz.height * 0.88),
        child: body,
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Color accent,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF131D33),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF24344F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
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
}
