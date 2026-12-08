import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/stress_colormap.dart';
import '../engine/version_manager.dart';
import '../models/structural_models.dart';

/// Draggable-style dark glass bottom sheet for inspecting & retrofitting a selected member on mobile.
class MobileMemberInspectorSheet extends StatelessWidget {
  final SimulationResult result;
  final MemberResult member;
  final void Function(String memberTag, MemberOverride? override)
      onMemberOverrideChanged;
  final void Function(RfiPinSpec pin) onAddRfiPin;

  const MobileMemberInspectorSheet({
    super.key,
    required this.result,
    required this.member,
    required this.onMemberOverrideChanged,
    required this.onAddRfiPin,
  });

  @override
  Widget build(BuildContext context) {
    final c = StressColormap.statusColor(member.codeRatio);
    final cc = member.codeCheck;
    final catalog = member.role == MemberRole.column
        ? SectionSpec.columnCatalog
        : SectionSpec.beamCatalog;
    final sameShapeCatalog =
        catalog.where((s) => s.shape == member.section.shape).toList();
    final idxInShape =
        sameShapeCatalog.indexWhere((s) => s.code == member.section.code);
    final canUpgrade =
        idxInShape >= 0 && idxInShape < sameShapeCatalog.length - 1;
    final canDowngrade = idxInShape > 0;
    final currentOv = result.config.memberOverrides[member.tag];

    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0E1628),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(
            top: BorderSide(color: Color(0xFF283B5E), width: 1.2),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF334155),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.withValues(alpha: 0.6)),
                    ),
                    child: Icon(
                      member.role == MemberRole.column
                          ? Icons.view_column_rounded
                          : Icons.horizontal_rule_rounded,
                      color: c,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${member.tag} (${member.section.code})',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (member.pinnedEnds) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF38BDF8)
                                      .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'Pin',
                                  style: TextStyle(
                                    color: Color(0xFF38BDF8),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${cc.codeStandard} • ${cc.governingMode} • ${member.floor}F',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.withValues(alpha: 0.7)),
                    ),
                    child: Text(
                      member.codeRatio.toStringAsFixed(3),
                      style: TextStyle(
                        color: c,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // KDS 41 Visual Progress Bars
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF1E2D4A)),
                ),
                child: Column(
                  children: [
                    _ratioBar(tr('Flexure Ratio', '휨 검토비 (Flexure)'), cc.flexureRatio),
                    const SizedBox(height: 8),
                    _ratioBar(tr('Shear Ratio', '전단 검토비 (Shear)'), cc.shearRatio),
                    const SizedBox(height: 8),
                    _ratioBar(tr('Axial + Bending (PMM)', '축력·휨 조합 (PMM)'), cc.pmmRatio),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Key Engineering Values Grid
              Row(
                children: [
                  Expanded(
                    child: _metricTile(
                      tr('Combined Stress', '조합응력'),
                      '${member.combinedStressMPa.toStringAsFixed(1)} MPa',
                      const Color(0xFF38BDF8),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricTile(
                      tr('Max Moment', '최대 모멘트'),
                      '${member.maxMomentKNm.toStringAsFixed(1)} kN·m',
                      const Color(0xFFE879F9),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _metricTile(
                      tr('Max Shear', '최대 전단력'),
                      '${member.maxShearKN.toStringAsFixed(1)} kN',
                      const Color(0xFFF59E0B),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricTile(
                      tr('Long-Term Defl. (Ie)', '장기처짐 (Ie)'),
                      '${cc.longTermDeflectionMm.toStringAsFixed(2)} mm',
                      const Color(0xFFA78BFA),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // One-Tap Section Upgrade / Downgrade
              Text(
                tr('1-Tap Section Upgrade & Override', '원터치 단면 보강 · 개별 변경'),
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFCBD5E1),
                        side: const BorderSide(color: Color(0xFF334155)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: canDowngrade
                          ? () {
                              HapticFeedback.selectionClick();
                              final target = sameShapeCatalog[idxInShape - 1];
                              onMemberOverrideChanged(
                                member.tag,
                                (currentOv ??
                                        MemberOverride(memberTag: member.tag))
                                    .copyWith(customSectionCode: target.code),
                              );
                            }
                          : null,
                      icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                      label: Text(
                        tr('Step Down', '단면 축소'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: canUpgrade
                          ? () {
                              HapticFeedback.mediumImpact();
                              final target = sameShapeCatalog[idxInShape + 1];
                              onMemberOverrideChanged(
                                member.tag,
                                (currentOv ??
                                        MemberOverride(memberTag: member.tag))
                                    .copyWith(customSectionCode: target.code),
                              );
                            }
                          : null,
                      icon: const Icon(Icons.upgrade_rounded, size: 17),
                      label: Text(
                        tr('Upgrade +1 Step', '단면 1단계 보강'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF24344F)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: catalog.any((s) => s.code == member.section.code)
                        ? member.section.code
                        : catalog.first.code,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF131D33),
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                    items: catalog
                        .map(
                          (s) => DropdownMenuItem<String>(
                            value: s.code,
                            child: Text(s.label, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (code) {
                      if (code == null) return;
                      HapticFeedback.selectionClick();
                      onMemberOverrideChanged(
                        member.tag,
                        (currentOv ?? MemberOverride(memberTag: member.tag))
                            .copyWith(customSectionCode: code),
                      );
                    },
                  ),
                ),
              ),
              if (member.role != MemberRole.column) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131D33),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF24344F)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('Beam End Pin Release', '보 양단 힌지 접합 (End Pin Release)'),
                          style: const TextStyle(
                            color: Color(0xFFE2E8F0),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Switch(
                        value: member.pinnedEnds,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          onMemberOverrideChanged(
                            member.tag,
                            (currentOv ?? MemberOverride(memberTag: member.tag))
                                .copyWith(pinnedEnds: v),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF59E0B),
                        side: BorderSide(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        final startNode = result.nodes.firstWhere(
                          (n) => n.id == member.startNodeId,
                          orElse: () => result.nodes.first,
                        );
                        final endNode = result.nodes.firstWhere(
                          (n) => n.id == member.endNodeId,
                          orElse: () => result.nodes.first,
                        );
                        final pin = RfiPinSpec(
                          id: 'RFI-${DateTime.now().millisecondsSinceEpoch % 1000}',
                          title: tr(
                            'Field check: ${member.tag} (${member.codeRatio.toStringAsFixed(2)})',
                            '${member.tag} (${member.codeRatio.toStringAsFixed(2)}) 현장 확인',
                          ),
                          floor: member.floor,
                          xM: (startNode.x + endNode.x) / 2.0,
                          yM: (startNode.y + endNode.y) / 2.0,
                          author: tr('Mobile Inspector', '모바일 현장점검'),
                        );
                        onAddRfiPin(pin);
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.push_pin_outlined, size: 16),
                      label: Text(
                        tr('Add 3D RFI Pin', '3D RFI 핀 등록'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  if (currentOv != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onMemberOverrideChanged(member.tag, null);
                      },
                      child: Text(
                        tr('Reset Default', '기본 복원'),
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ratioBar(String label, double ratio) {
    final color = StressColormap.statusColor(ratio);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5),
              ),
            ),
            Text(
              '${(ratio * 100).toStringAsFixed(1)}%',
              style: TextStyle(
                color: color,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: const Color(0xFF1E293B),
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _metricTile(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF131D33),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF1E2D4A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Mobile Quick Field Action Sheet opened from the 3D Viewport FAB.
class MobileQuickFieldSheet extends StatefulWidget {
  final BuildingConfig config;
  final ValueChanged<BuildingConfig> onConfigChanged;
  final VoidCallback onCaptureBaseline;
  final void Function(String note, Iso19650Status status) onCommitRevision;
  final VoidCallback? onOpenEasyGuide;
  final VoidCallback? onOpenEngineeringLab;
  final VoidCallback? onExportPdfReport;
  final VoidCallback? onOpenVersionDialog;
  final VoidCallback? onOpenKreateLink;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final bool canUndo;
  final bool canRedo;
  final bool hasUpdate;

  const MobileQuickFieldSheet({
    super.key,
    required this.config,
    required this.onConfigChanged,
    required this.onCaptureBaseline,
    required this.onCommitRevision,
    this.onOpenEasyGuide,
    this.onOpenEngineeringLab,
    this.onExportPdfReport,
    this.onOpenVersionDialog,
    this.onOpenKreateLink,
    this.onUndo,
    this.onRedo,
    this.canUndo = false,
    this.canRedo = false,
    this.hasUpdate = false,
  });

  @override
  State<MobileQuickFieldSheet> createState() => _MobileQuickFieldSheetState();
}

class _MobileQuickFieldSheetState extends State<MobileQuickFieldSheet> {
  late int _loadFloor;
  double _loadKN = 90.0;
  bool _isLiveLoad = true;
  late final TextEditingController _loadLabelCtrl;
  final _rfiTitleCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadLabelCtrl = TextEditingController(
      text: tr('Site Heavy Equipment', '현장 중량장비'),
    );
    _loadFloor = (widget.config.stories / 2).ceil().clamp(1, widget.config.stories);
  }

  @override
  void dispose() {
    _loadLabelCtrl.dispose();
    _rfiTitleCtrl.dispose();
    super.dispose();
  }

  void _addQuickPointLoad() {
    HapticFeedback.mediumImpact();
    final cfg = widget.config;
    final newLoad = PointLoadSpec(
      id: 'PL-M${DateTime.now().millisecondsSinceEpoch % 1000}',
      label: _loadLabelCtrl.text.trim().isEmpty
          ? tr('Site Point Load', '현장 집중하중')
          : _loadLabelCtrl.text.trim(),
      floor: _loadFloor.clamp(1, cfg.stories),
      xM: cfg.totalWidthX / 2.0,
      yM: cfg.totalDepthY / 2.0,
      loadKN: _loadKN,
      isLiveLoad: _isLiveLoad,
    );
    widget.onConfigChanged(
      cfg.copyWith(pointLoads: [...cfg.pointLoads, newLoad]),
    );
    Navigator.of(context).pop();
  }

  void _addQuickRfi() {
    HapticFeedback.lightImpact();
    final cfg = widget.config;
    final title = _rfiTitleCtrl.text.trim().isEmpty
        ? tr(
            '${_loadFloor}F field structural check request',
            '${_loadFloor}F 현장 구조 검토 요청',
          )
        : _rfiTitleCtrl.text.trim();
    final pin = RfiPinSpec(
      id: 'RFI-M${DateTime.now().millisecondsSinceEpoch % 1000}',
      title: title,
      floor: _loadFloor.clamp(1, cfg.stories),
      xM: cfg.totalWidthX * 0.5,
      yM: cfg.totalDepthY * 0.5,
      author: tr('Mobile Field Eng.', '모바일 현장엔지니어'),
    );
    widget.onConfigChanged(
      cfg.copyWith(rfiPins: [...cfg.rfiPins, pin]),
    );
    Navigator.of(context).pop();
  }

  Widget _quickActionTile({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    final enabled = onTap != null;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                Navigator.of(context).pop();
                onTap();
              }
            : null,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: enabled
                ? color.withValues(alpha: 0.14)
                : const Color(0xFF131D33).withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: enabled
                  ? color.withValues(alpha: 0.5)
                  : const Color(0xFF1E2D4A),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 19,
                color: enabled ? color : const Color(0xFF475569),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: enabled ? Colors.white : const Color(0xFF64748B),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    return SafeArea(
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
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF334155),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(
                    Icons.bolt_rounded,
                    color: Color(0xFF38BDF8),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Mobile Quick Field Actions', '모바일 현장 빠른 작업'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${AppVersionInfo.appName} ${AppVersionInfo.displayVersion}',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onOpenVersionDialog != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onOpenVersionDialog!();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: (widget.hasUpdate
                                    ? const Color(0xFF0EA5E9)
                                    : const Color(0xFF1E293B))
                                .withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: widget.hasUpdate
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFF334155),
                            ),
                          ),
                          child: Text(
                            widget.hasUpdate
                                ? tr('Update Available', '업데이트 있음')
                                : 'v${AppVersionInfo.currentVersion}',
                            style: TextStyle(
                              color: widget.hasUpdate
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFFCBD5E1),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      color: Color(0xFF94A3B8),
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 0. Mobile Quick Commercial & Undo Action Grid
              Row(
                children: [
                  _quickActionTile(
                    icon: Icons.lightbulb_outline_rounded,
                    label: tr('Easy Guide', '쉬운 설명'),
                    color: const Color(0xFF10B981),
                    onTap: widget.onOpenEasyGuide,
                  ),
                  const SizedBox(width: 6),
                  _quickActionTile(
                    icon: Icons.science_outlined,
                    label: tr('Eng. Lab', '정밀해석실'),
                    color: const Color(0xFF38BDF8),
                    onTap: widget.onOpenEngineeringLab,
                  ),
                  const SizedBox(width: 6),
                  _quickActionTile(
                    icon: Icons.hub_rounded,
                    label: 'Kreate',
                    color: const Color(0xFF2DD4BF),
                    onTap: widget.onOpenKreateLink,
                  ),
                  const SizedBox(width: 6),
                  _quickActionTile(
                    icon: Icons.picture_as_pdf_rounded,
                    label: 'A4 PDF',
                    color: const Color(0xFFF59E0B),
                    onTap: widget.onExportPdfReport,
                  ),
                  const SizedBox(width: 6),
                  _quickActionTile(
                    icon: Icons.undo_rounded,
                    label: tr('Undo', '되돌리기'),
                    color: const Color(0xFFA78BFA),
                    onTap: widget.canUndo ? widget.onUndo : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // 1. Building Presets Carousel
              _sectionTitle(tr('Quick Building Presets', '건물 프리셋 빠른 전환')),
              const SizedBox(height: 8),
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: BuildingPresets.all.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final preset = BuildingPresets.all[index];
                    final selected = preset.name == cfg.name;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onConfigChanged(preset);
                        Navigator.of(context).pop();
                      },
                      child: Container(
                        width: 175,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: selected
                              ? const Color(0xFF0EA5E9).withValues(alpha: 0.18)
                              : const Color(0xFF131D33),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF24344F),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              preset.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: selected
                                    ? const Color(0xFF38BDF8)
                                    : Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${preset.material.code} • ${preset.baysX}×${preset.baysY} ${preset.stories}F',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              // 2. Load Combination Quick Chips
              _sectionTitle(tr('KDS 41 Load Combinations', 'KDS 41 하중 조합 전환')),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: LoadCombinationType.values.map((lc) {
                  final active = cfg.loadCombination == lc;
                  final shortLabel = switch (lc) {
                    LoadCombinationType.service => tr('LC1 Service', 'LC1 사용성'),
                    LoadCombinationType.ulsDead => 'LC2 1.4D',
                    LoadCombinationType.ulsGravity => 'LC3 1.2D+1.6L',
                    LoadCombinationType.patternLive => tr('LC4 Pattern', 'LC4 체커보드'),
                    LoadCombinationType.ulsSeismicX => tr('LC5 Seismic Ex', 'LC5 지진 Ex'),
                    LoadCombinationType.ulsSeismicY => tr('LC6 Seismic Ey', 'LC6 지진 Ey'),
                    LoadCombinationType.ulsWindX => tr('LC7 Wind Wx', 'LC7 풍 Wx'),
                  };
                  return ChoiceChip(
                    label: Text(
                      shortLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: active
                            ? Colors.white
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    selected: active,
                    selectedColor: const Color(0xFF0EA5E9),
                    backgroundColor: const Color(0xFF131D33),
                    side: BorderSide(
                      color: active
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFF24344F),
                    ),
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      widget.onConfigChanged(cfg.copyWith(loadCombination: lc));
                      Navigator.of(context).pop();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              // 3. Quick Point Load Placement
              _sectionTitle(tr('Quick Concentrated Equipment Load', '내부 장비 집중하중 빠른 추가')),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF24344F)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _loadLabelCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: tr(
                          'Equipment Name (e.g., Chiller, Transformer, Rack)',
                          '장비명 (예: 냉동기, 변압기, 서버랙)',
                        ),
                        labelStyle: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11.5,
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          tr('Floor:', '설치 층:'),
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (int f = 1; f <= cfg.stories; f++)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(
                                        '${f}F',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      selected: _loadFloor == f,
                                      selectedColor: const Color(0xFF0EA5E9),
                                      backgroundColor: const Color(0xFF0E1628),
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) =>
                                          setState(() => _loadFloor = f),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          tr('Load Magnitude:', '하중 크기:'),
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${_loadKN.toStringAsFixed(0)} kN',
                          style: const TextStyle(
                            color: Color(0xFF38BDF8),
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        const Spacer(),
                        ChoiceChip(
                          label: Text(
                            _isLiveLoad
                                ? tr('Live (L)', '활하중(L)')
                                : tr('Dead (D)', '고정(D)'),
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: _isLiveLoad,
                          selectedColor: const Color(0xFF6366F1),
                          backgroundColor: const Color(0xFF0E1628),
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) => setState(() => _isLiveLoad = v),
                        ),
                      ],
                    ),
                    Slider(
                      value: _loadKN,
                      min: 20,
                      max: 300,
                      divisions: 28,
                      activeColor: const Color(0xFF38BDF8),
                      onChanged: (v) => setState(() => _loadKN = v),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                        ),
                        onPressed: _addQuickPointLoad,
                        icon: const Icon(Icons.add_circle_outline, size: 17),
                        label: Text(
                          tr(
                            'Place Point Load at 3D Floor Center',
                            '3D 모델 중앙에 집중하중 즉시 배치',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // 4. Quick 3D RFI Pin
              _sectionTitle(tr('Add Field 3D RFI Issue Pin', '현장 3D RFI 질의 핀 추가')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rfiTitleCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 12.5),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: tr(
                          'e.g., Inspect 3F beam crack suspicion',
                          '예: 3층 보 균열 의심 확인',
                        ),
                        hintStyle: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _addQuickRfi,
                    icon: const Icon(Icons.push_pin_rounded, size: 16),
                    label: Text(
                      tr('Add', '등록'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // 5. Quick Snapshots
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFA78BFA),
                        side: BorderSide(
                          color: const Color(0xFFA78BFA).withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        widget.onCaptureBaseline();
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                      label: Text(
                        tr('Save Baseline', '기준안 저장'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF10B981),
                        side: BorderSide(
                          color: const Color(0xFF10B981).withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        widget.onCommitRevision(
                          tr('Mobile field check snapshot', '모바일 현장 점검 스냅샷'),
                          Iso19650Status.wip,
                        );
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                      label: Text(
                        tr('Save Revision', '리비전 저장'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFFCBD5E1),
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// Compact touch gesture guide bottom sheet for mobile 3D viewport.
class MobileGestureGuideSheet extends StatelessWidget {
  const MobileGestureGuideSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0E1628),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(
            top: BorderSide(color: Color(0xFF283B5E), width: 1.2),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF334155),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              tr('Mobile 3D Touch Gesture Guide', '모바일 3D 터치 제스처 가이드'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            _row(
              Icons.swipe_rounded,
              tr('1-Finger Drag', '1손가락 드래그'),
              tr('Free 360° 3D structural frame orbit', '3D 구조 골조 360° 자유 회전'),
            ),
            _row(
              Icons.pinch_rounded,
              tr('2-Finger Pinch & Pan', '2손가락 핀치 · 이동'),
              tr('Zoom in/out and pan camera smoothly', '확대/축소 및 화면 패닝 이동'),
            ),
            _row(
              Icons.touch_app_rounded,
              tr('Double Tap', '더블 탭'),
              tr('Reset camera angle (ISO) & zoom instantly', '카메라 시점(ISO) 및 줌 즉시 초기화'),
            ),
            _row(
              Icons.ads_click_rounded,
              tr('Tap Beam / Column', '보·기둥 부재 탭'),
              tr('Inspect KDS 41 ratio & 1-tap section upgrade', 'KDS 41 검토비 확인 및 원터치 단면 보강'),
            ),
            _row(
              Icons.fullscreen_rounded,
              tr('Fullscreen 3D Button', '전체화면 3D 버튼'),
              tr('Hide HUD panels for immersive model view', 'HUD를 숨기고 전체 화면으로 모델 정밀 탐색'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(IconData icon, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: const Color(0xFF38BDF8), size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
