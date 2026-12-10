import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../engine/app_l10n.dart';
import '../engine/file_saver.dart';
import '../engine/glb_stress_exporter.dart';
import '../engine/mgt_exporter.dart';
import '../engine/midas_api_client.dart';
import '../engine/stress_colormap.dart';
import '../engine/version_manager.dart';
import '../models/structural_models.dart';
import 'member_pmm_and_probe_dialog.dart';

enum _ExportFormat { mgt, midasApi, htmlReport, csv, projectJson }

/// Right-hand (or mobile tab) KDS 41 analytics, Before/After comparison, QA/QC Gate 1-3,
/// and multi-format export (.mgt, printable HTML/PDF report, CSV, .bims JSON, Kreate .glb, Engineer .zip).
class AnalysisResultsPanel extends StatefulWidget {
  final SimulationResult result;
  final int? selectedMemberId;
  final ValueChanged<int?> onSelectMember;
  final BaselineSnapshot? baseline;
  final VoidCallback? onCaptureBaseline;
  final VoidCallback? onClearBaseline;
  final bool showExportOnly;
  final bool showAnalyticsOnly;
  final Widget? plainLanguageBanner;
  final VoidCallback? onExportPdfReport;
  final VoidCallback? onExportEngineerPackage;
  final VoidCallback? onOpenVersionDialog;
  final VoidCallback? onOpenKreateLink;

  const AnalysisResultsPanel({
    super.key,
    required this.result,
    required this.selectedMemberId,
    required this.onSelectMember,
    this.baseline,
    this.onCaptureBaseline,
    this.onClearBaseline,
    this.showExportOnly = false,
    this.showAnalyticsOnly = false,
    this.plainLanguageBanner,
    this.onExportPdfReport,
    this.onExportEngineerPackage,
    this.onOpenVersionDialog,
    this.onOpenKreateLink,
  });

  @override
  State<AnalysisResultsPanel> createState() => _AnalysisResultsPanelState();
}

class _AnalysisResultsPanelState extends State<AnalysisResultsPanel> {
  int _tabIndex = 0;
  _ExportFormat _exportFormat = _ExportFormat.mgt;

  @override
  Widget build(BuildContext context) {
    if (widget.showExportOnly) {
      return _buildExportView(context);
    }
    if (widget.showAnalyticsOnly) {
      return _buildAnalyticsView(context);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SegmentedButton<int>(
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              backgroundColor: const Color(0xFF0E1627),
              selectedBackgroundColor: const Color(0xFF38BDF8),
              selectedForegroundColor: const Color(0xFF0A0F1C),
              foregroundColor: const Color(0xFFCBD5E1),
              side: const BorderSide(color: Color(0xFF24344F)),
            ),
            segments: [
              const ButtonSegment(
                value: 0,
                icon: Icon(Icons.analytics_outlined, size: 15),
                label: Text('KDS 41·QA', style: TextStyle(fontSize: 11.5)),
              ),
              ButtonSegment(
                value: 1,
                icon: const Icon(Icons.file_download_outlined, size: 15),
                label: Text(
                  tr('Export', '내보내기'),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
            selected: {_tabIndex},
            onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
          ),
        ),
        Expanded(
          child: _tabIndex == 0
              ? _buildAnalyticsView(context)
              : _buildExportView(context),
        ),
      ],
    );
  }

  Widget _buildAnalyticsView(BuildContext context) {
    final res = widget.result;
    final qa = res.qaQc;

    final sortedMembers = [...res.members]
      ..sort((a, b) => b.codeRatio.compareTo(a.codeRatio));
    final topMembers = sortedMembers.take(15).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
      children: [
        if (widget.plainLanguageBanner != null) ...[
          widget.plainLanguageBanner!,
          const SizedBox(height: 10),
        ],
        if (topMembers.isNotEmpty) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('resultsOpenPmmProbeButton'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                side: const BorderSide(color: Color(0xFF38BDF8)),
                foregroundColor: const Color(0xFF7DD3FC),
                backgroundColor: const Color(0xFF0E1D34),
              ),
              onPressed: () {
                final target = widget.selectedMemberId != null
                    ? res.members.firstWhere(
                        (m) => m.id == widget.selectedMemberId,
                        orElse: () => topMembers.first,
                      )
                    : topMembers.first;
                showDialog<void>(
                  context: context,
                  builder: (_) => MemberPmmAndProbeDialog(
                    result: res,
                    member: target,
                  ),
                );
              },
              icon: const Icon(Icons.analytics_outlined, size: 15),
              label: Text(
                tr(
                  'Open P-M Diagram · Force Probe · KDS Calc Sheet',
                  '부재 P-M 상관도 · 내력 스캐너 · KDS 계산서 열기',
                ),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        // 1. Before / After Design Comparison Card
        _card(
          title: tr('Before / After Comparison (What-if)', '보강 전/후 대안 비교 (What-if)'),
          icon: Icons.compare_arrows_rounded,
          child: _buildComparisonWidget(res),
        ),
        const SizedBox(height: 10),

        // 2. QA/QC Gate 1~3 Verification Card
        _card(
          title: tr('BEP QA/QC Verification Gates (1~3)', 'BEP QA/QC 검증 게이트 (Gate 1~3)'),
          icon: Icons.verified_user_outlined,
          child: Column(
            children: [
              _gateRow(
                tr('Gate 1: Node/Member Topology', 'Gate 1: 절점·요소 정합성'),
                tr(
                  '${res.nodes.length} Nodes / ${res.members.length} Members (0 Orphan)',
                  '절점 ${res.nodes.length} / 부재 ${res.members.length} (미연결 0)',
                ),
                qa.gate1TopologyPass,
              ),
              const SizedBox(height: 6),
              _gateRow(
                tr('Gate 2: Factored Load Tally', 'Gate 2: 내부 하중 집계'),
                tr(
                  'Total Factored Load ${qa.totalFactoredLoadKN.toStringAsFixed(0)} kN',
                  '총 계수하중 ${qa.totalFactoredLoadKN.toStringAsFixed(0)} kN',
                ),
                qa.gate2LoadsPass,
              ),
              const SizedBox(height: 6),
              _gateRow(
                tr('Gate 3: Static Equilibrium (ΣFz = ΣRz)', 'Gate 3: 정적 평형 검산 (ΣFz = ΣRz)'),
                tr(
                  'Vertical Reaction ${qa.totalSupportReactionKN.toStringAsFixed(0)} kN (Err ${qa.equilibriumErrorPercent.toStringAsFixed(3)}%)',
                  '수직반력 ${qa.totalSupportReactionKN.toStringAsFixed(0)} kN (오차 ${qa.equilibriumErrorPercent.toStringAsFixed(3)}%)',
                ),
                qa.gate3EquilibriumPass,
              ),
              if (qa.totalLateralLoadKN > 1.0) ...[
                const SizedBox(height: 6),
                _gateRow(
                  tr('Gate 3: Lateral Equilibrium (ΣFh = ΣRh)', 'Gate 3: 수평 횡하중 평형 (ΣFh = ΣRh)'),
                  tr(
                    'Base Shear ${qa.totalLateralReactionKN.toStringAsFixed(0)} kN (Err ${qa.lateralEquilibriumErrorPercent.toStringAsFixed(3)}%)',
                    '밑면전단력 ${qa.totalLateralReactionKN.toStringAsFixed(0)} kN (오차 ${qa.lateralEquilibriumErrorPercent.toStringAsFixed(3)}%)',
                  ),
                  qa.lateralEquilibriumErrorPercent < 0.1,
                ),
                const SizedBox(height: 6),
                _gateRow(
                  tr('Gate 3: Story Drift Ratio (≤ 0.015)', 'Gate 3: 층간변위각 (KDS 41 ≤ 0.015)'),
                  tr(
                    'Max Δ/h=${qa.maxDriftRatio.toStringAsFixed(4)} • P-Δ θ=${qa.maxPDeltaTheta.toStringAsFixed(3)}',
                    '최대 Δ/h=${qa.maxDriftRatio.toStringAsFixed(4)} • P-Δ θ=${qa.maxPDeltaTheta.toStringAsFixed(3)}',
                  ),
                  qa.gate3DriftPass,
                ),
              ],
              const SizedBox(height: 6),
              _gateRow(
                tr('Gate 3: KDS 41 Strength & Punching', 'Gate 3: KDS 41 강도·펀칭전단'),
                qa.overstressedMemberCount == 0 && qa.maxPunchingShearRatio <= 1.0
                    ? tr(
                        'All Members OK (Punching ${qa.maxPunchingShearRatio.toStringAsFixed(2)})',
                        '전 부재 안전 (펀칭비 ${qa.maxPunchingShearRatio.toStringAsFixed(2)})',
                      )
                    : tr(
                        '${qa.overstressedMemberCount} NG / Punching ${qa.maxPunchingShearRatio.toStringAsFixed(2)}',
                        'NG ${qa.overstressedMemberCount}개 / 펀칭비 ${qa.maxPunchingShearRatio.toStringAsFixed(2)}',
                      ),
                qa.gate3StressPass,
              ),
              const SizedBox(height: 6),
              _gateRow(
                tr('Gate 3: Long-Term Deflection (L/240)', 'Gate 3: 보 장기처짐 사용성 (L/240)'),
                tr(
                  'Max Deflection ${res.maxDeflectionMm.toStringAsFixed(2)} mm',
                  '최대 처짐 ${res.maxDeflectionMm.toStringAsFixed(2)} mm',
                ),
                qa.gate3DeflectionPass,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (res.config.loadCombination.hasLateralLoad && res.storyDrifts.isNotEmpty) ...[
          _card(
            title: tr('Story Drift & P-Delta Profile', '층간변위(Story Drift) 및 P-Delta 분포'),
            icon: Icons.bar_chart_rounded,
            child: _buildStoryDriftChart(res.storyDrifts),
          ),
          const SizedBox(height: 10),
        ],

        if (res.shearWalls.isNotEmpty) ...[
          _card(
            title: tr('Core Shear Wall (2D Q4 Shell) Check', '코어 전단벽 (2D Q4 Shell) 전단 검토'),
            icon: Icons.view_column_rounded,
            child: _buildShearWallSummary(res.shearWalls),
          ),
          const SizedBox(height: 10),
        ],

        // 3. Internal Gravity Load Breakdown
        _card(
          title: tr('Internal Gravity Load Breakdown (Unfactored)', '내부 하중 구성 (비계수 기준)'),
          icon: Icons.pie_chart_outline_rounded,
          child: _buildLoadBreakdown(qa),
        ),
        const SizedBox(height: 10),

        // 4. Top Vulnerable Members by KDS 41 Code Ratio
        _card(
          title: tr('Critical Members (Click to Highlight 3D)', 'KDS 41 주요 취약부재 (클릭 시 3D 강조)'),
          icon: Icons.format_list_numbered_rounded,
          child: Column(
            children: [
              ...topMembers.map((m) {
              final selected = m.id == widget.selectedMemberId;
              final statusColor = StressColormap.statusColor(m.codeRatio);
              return InkWell(
                onTap: () => widget.onSelectMember(selected ? null : m.id),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFF1E3A5F)
                        : const Color(0xFF0C1322),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFF1F2F4D),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${m.tag}${m.pinnedEnds ? " [P]" : ""}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              m.section.code,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                          Text(
                            'KDS ${m.codeRatio.toStringAsFixed(3)}',
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: m.codeRatio.clamp(0.0, 1.0),
                          minHeight: 4,
                          backgroundColor: const Color(0xFF1E293B),
                          valueColor: AlwaysStoppedAnimation(statusColor),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${m.codeCheck.governingMode} • σ=${m.combinedStressMPa.toStringAsFixed(1)}MPa',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 10,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'δ=${m.codeCheck.longTermDeflectionMm.toStringAsFixed(1)}mm',
                            style: const TextStyle(
                              color: Color(0xFFA78BFA),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildComparisonWidget(SimulationResult res) {
    final base = widget.baseline;
    if (base == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'Save the current model as a pre-retrofit baseline snapshot, then modify sections or loads to compare stress, deflection, and quantities instantly.',
              '현재 모델을 기준안(보강 전)으로 스냅샷 저장한 뒤 단면이나 하중을 변경하면 응력·처짐·물량 변화를 즉시 비교합니다.',
            ),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: widget.onCaptureBaseline,
            icon: const Icon(Icons.bookmark_add_outlined, size: 15),
            label: Text(
              tr('Save Baseline Snapshot (Pre-Retrofit)', '현재안 스냅샷 저장 (보강 전 기준)'),
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ],
      );
    }

    final dRatio = res.maxCodeRatio - base.maxCodeRatio;
    final dDefl = res.maxDeflectionMm - base.maxDeflectionMm;
    final dConc = res.takeoff.concreteVolumeM3 - base.takeoff.concreteVolumeM3;
    final dSteel = res.takeoff.steelWeightTon - base.takeoff.steelWeightTon;

    Widget diffRow(String label, String before, String after, double delta) {
      final good = delta <= 0.0001;
      final c = delta.abs() < 0.001
          ? const Color(0xFF94A3B8)
          : (good ? const Color(0xFF10B981) : const Color(0xFFF87171));
      final sign = delta > 0 ? '+' : '';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
              ),
            ),
            Text(
              '$before → $after ($sign${delta.toStringAsFixed(2)})',
              style: TextStyle(
                color: c,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        diffRow(
          tr('Max KDS 41 Ratio', 'KDS 41 최대비'),
          base.maxCodeRatio.toStringAsFixed(2),
          res.maxCodeRatio.toStringAsFixed(2),
          dRatio,
        ),
        diffRow(
          tr('Max Deflection (mm)', '최대 처짐 (mm)'),
          base.maxDeflectionMm.toStringAsFixed(1),
          res.maxDeflectionMm.toStringAsFixed(1),
          dDefl,
        ),
        if (res.config.material.isSteel)
          diffRow(
            tr('Steel Weight (ton)', '철골 물량 (ton)'),
            base.takeoff.steelWeightTon.toStringAsFixed(1),
            res.takeoff.steelWeightTon.toStringAsFixed(1),
            dSteel,
          )
        else
          diffRow(
            tr('Concrete Volume (m³)', '콘크리트 (m³)'),
            base.takeoff.concreteVolumeM3.toStringAsFixed(0),
            res.takeoff.concreteVolumeM3.toStringAsFixed(0),
            dConc,
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: widget.onCaptureBaseline,
                child: Text(
                  tr('Update Baseline', '기준 갱신'),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: widget.onClearBaseline,
                child: Text(
                  tr('Clear Comparison', '비교 해제'),
                  style: const TextStyle(fontSize: 11, color: Color(0xFFF87171)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLoadBreakdown(QaQcReport qa) {
    final total = qa.totalSelfWeightKN +
        qa.totalSdlKN +
        qa.totalLiveKN +
        qa.totalPointLoadKN +
        qa.totalLineLoadKN +
        qa.totalPatchLoadKN;
    final safeTotal = total > 1e-6 ? total : 1.0;

    final entries = [
      (tr('Self-Weight (SW)', '자중 (Self-Weight)'), qa.totalSelfWeightKN, const Color(0xFF38BDF8)),
      (tr('Superimposed Dead (SDL)', '마감·설비 (SDL)'), qa.totalSdlKN, const Color(0xFF818CF8)),
      (tr('Floor Live Load (LL)', '바닥 활하중 (LL)'), qa.totalLiveKN, const Color(0xFF34D399)),
      (tr('Equipment Point Loads', '장비 집중하중'), qa.totalPointLoadKN, const Color(0xFFFF4D6D)),
      (tr('Wall Line Loads', '벽체 선하중'), qa.totalLineLoadKN, const Color(0xFFF59E0B)),
      (tr('Zone Patch Loads', '구역 할증하중'), qa.totalPatchLoadKN, const Color(0xFFC084FC)),
    ].where((e) => e.$2 > 0.01 || e.$1.contains('Self-Weight')).toList();

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 10,
            child: Row(
              children: entries.map((e) {
                final flex = ((e.$2 / safeTotal) * 1000).round().clamp(0, 1000);
                if (flex <= 0) return const SizedBox.shrink();
                return Expanded(flex: flex, child: Container(color: e.$3));
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        ...entries.map((e) {
          final pct = (e.$2 / safeTotal) * 100.0;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: e.$3,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    e.$1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                  ),
                ),
                Text(
                  '${e.$2.toStringAsFixed(0)} kN (${pct.toStringAsFixed(1)}%)',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildStoryDriftChart(List<StoryDriftResult> drifts) {
    final reversed = drifts.reversed.toList();
    return Column(
      children: reversed.map((sd) {
        final ratioToLimit = (sd.driftRatio / sd.allowableDriftRatio).clamp(0.0, 1.2);
        final c = sd.isDriftPass
            ? (ratioToLimit > 0.75 ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8))
            : const Color(0xFFEF4444);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${sd.floor}F',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: ratioToLimit.clamp(0.0, 1.0),
                        minHeight: 7,
                        backgroundColor: const Color(0xFF1E293B),
                        valueColor: AlwaysStoppedAnimation(c),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Δ/h=${sd.driftRatio.toStringAsFixed(4)} (${sd.avgLateralDispMm.toStringAsFixed(1)}mm)',
                    style: TextStyle(
                      color: c,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildShearWallSummary(List<ShearWallResult> walls) {
    final sorted = [...walls]
      ..sort((a, b) => b.utilizationRatio.compareTo(a.utilizationRatio));
    return Column(
      children: sorted.take(6).map((w) {
        final c = StressColormap.statusColor(w.utilizationRatio);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${w.wallId} (${w.thicknessMm.toStringAsFixed(0)}mm)',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                ),
              ),
              Text(
                tr(
                  'V=${w.shearForceKN.toStringAsFixed(0)}kN • Ratio ${w.utilizationRatio.toStringAsFixed(2)}',
                  'V=${w.shearForceKN.toStringAsFixed(0)}kN • 비 ${w.utilizationRatio.toStringAsFixed(2)}',
                ),
                style: TextStyle(
                  color: c,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildExportView(BuildContext context) {
    final (String content, String ext, String label) = switch (_exportFormat) {
      _ExportFormat.mgt => (
          MidasMgtExporter.generateMgt(widget.result),
          'mgt',
          'midas Gen (.mgt)',
        ),
      _ExportFormat.midasApi => (
          MidasGenApiClient.buildPrettyJson(widget.result),
          'json',
          'midas Gen NX REST API JSON',
        ),
      _ExportFormat.htmlReport => (
          MidasMgtExporter.generatePrintableHtmlReport(
            widget.result,
            baseline: widget.baseline,
          ),
          'html',
          tr('Printable Calculation Report (.html)', '인쇄·PDF용 검토서 (.html)'),
        ),
      _ExportFormat.csv => (
          MidasMgtExporter.generateMemberCsv(widget.result),
          'csv',
          tr('All-Member Stress Table (.csv)', '전수 부재 응력표 (.csv)'),
        ),
      _ExportFormat.projectJson => (
          MidasMgtExporter.generateProjectJson(widget.result.config),
          'bims',
          tr('Project File (.bims)', '프로젝트 파일 (.bims)'),
        ),
    };

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF24344F)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.verified_outlined,
                  size: 16,
                  color: Color(0xFF38BDF8),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${AppVersionInfo.appName} ${AppVersionInfo.displayVersion}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        tr(
                          'Engine: ${widget.result.solverEngineLabel}',
                          '엔진: ${widget.result.solverEngineLabel}',
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onOpenVersionDialog != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF38BDF8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: widget.onOpenVersionDialog,
                    icon: const Icon(Icons.system_update_alt_rounded, size: 14),
                    label: Text(
                      tr('Update', '업데이트'),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1D2F),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFF2DD4BF).withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.hub_rounded,
                  size: 16,
                  color: Color(0xFF2DD4BF),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Kreate 3D CAD Live Link / .glb', 'Kreate 3D CAD 연동 · .glb'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (widget.onOpenKreateLink != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF2DD4BF),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: widget.onOpenKreateLink,
                    child: Text(
                      tr('Live Link', '실시간 연동'),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                const SizedBox(width: 4),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7DD3FC),
                    side: const BorderSide(color: Color(0xFF38BDF8)),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () async {
                    final bytes = GlbStressExporter.buildGlbBytes(
                      result: widget.result,
                      includeSlabs: true,
                    );
                    final fileName =
                        'BIM_StressSim_Kreate_${DateTime.now().millisecondsSinceEpoch % 100000}.glb';
                    final savedPath = await saveBinaryFileNative(fileName, bytes);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            savedPath != null
                                ? tr(
                                    'Saved Kreate 3D Stress .glb: $savedPath',
                                    'Kreate 3D 응력 .glb 저장 완료: $savedPath',
                                  )
                                : tr(
                                    'Direct .glb save is unsupported on this platform.',
                                    '현재 플랫폼에서는 .glb 파일 직접 저장을 지원하지 않습니다.',
                                  ),
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text(
                    '.glb',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _formatChip(_ExportFormat.mgt, 'midas .mgt'),
              _formatChip(_ExportFormat.midasApi, 'midas API'),
              _formatChip(_ExportFormat.htmlReport, 'PDF/HTML'),
              _formatChip(_ExportFormat.csv, tr('Members .csv', '부재표 .csv')),
              _formatChip(_ExportFormat.projectJson, tr('Save .bims', '저장 .bims')),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: content));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr(
                              'Copied $label to clipboard.',
                              '$label 내용이 클립보드에 복사되었습니다.',
                            ),
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: Text(
                    tr('Copy', '복사'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: () async {
                    final fileName =
                        'bim_stress_${DateTime.now().millisecondsSinceEpoch % 100000}.$ext';
                    final savedPath = await saveTextFileNative(fileName, content);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            savedPath != null
                                ? tr('File saved: $savedPath', '파일 저장 완료: $savedPath')
                                : tr(
                                    'On web, please use the Copy button.',
                                    '웹 환경에서는 클립보드 복사 버튼을 이용해 주세요.',
                                  ),
                          ),
                          duration: const Duration(seconds: 3),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.save_alt_rounded, size: 15),
                  label: Text(
                    tr('Save File', '파일 저장'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
          if (widget.onExportPdfReport != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                onPressed: widget.onExportPdfReport,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: Text(
                  tr(
                    'Export & Share A4 PDF Structural Report (2D Heatmap · KDS 41 · Sign-off)',
                    'A4 정식 PDF 구조검토서 발급 & 공유 (2D 히트맵 · KDS 41 · 서명란)',
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
          if (widget.onExportEngineerPackage != null) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: const Key('exportEngineerZipButton'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF172B4D),
                  foregroundColor: const Color(0xFF7DD3FC),
                  side: const BorderSide(color: Color(0xFF38BDF8)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                onPressed: widget.onExportEngineerPackage,
                icon: const Icon(Icons.folder_zip_rounded, size: 16),
                label: Text(
                  tr(
                    '1-Click Engineer Package (.zip: A4 PDF + KDS Calc + Midas .mgt + IFC4x3 + .bims)',
                    '원클릭 구조기술사 패키지 (.zip: A4 PDF + 상세 구조계산서 + Midas .mgt + IFC4x3 + .bims)',
                  ),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
          if (_exportFormat == _ExportFormat.midasApi) ...[
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: () => _showMidasApiPushDialog(context),
              icon: const Icon(Icons.cloud_upload_outlined, size: 15),
              label: Text(
                tr(
                  'Push Live to midas Gen NX API (MAPI-Key)',
                  'midas Gen NX API 실시간 전송 (MAPI-Key)',
                ),
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF090E1A),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF24344F)),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  content,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    color: Color(0xFFCBD5E1),
                    fontSize: 10.5,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMidasApiPushDialog(BuildContext context) async {
    final urlCtrl = TextEditingController(
      text: 'https://moa-engineers.midasit.com:443/gen',
    );
    final keyCtrl = TextEditingController();

    final submit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131D33),
        title: Text(
          tr('midas Gen NX REST API Live Push', 'midas Gen NX REST API 실시간 푸시'),
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'Enter the API Base URL and MAPI-Key of your running midas Gen NX workstation to push nodes (/db/node) and elements (/db/elem).',
                  '실행 중인 midas Gen NX 워크스테이션의 API Base URL과 MAPI-Key를 입력하면 절점(/db/node)과 부재(/db/elem)를 직접 전송합니다.',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: urlCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'midas Gen API Base URL',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: keyCtrl,
                obscureText: true,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'MAPI-Key',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Push API', 'API 전송')),
          ),
        ],
      ),
    );

    if (submit == true) {
      final resp = await MidasGenApiClient.pushToLiveEndpoint(
        baseUrl: urlCtrl.text,
        mapiKey: keyCtrl.text,
        result: widget.result,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(resp.message)),
        );
      }
    }
    urlCtrl.dispose();
    keyCtrl.dispose();
  }

  Widget _formatChip(_ExportFormat fmt, String label) {
    final selected = _exportFormat == fmt;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: selected ? const Color(0xFF0A0F1C) : Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xFF38BDF8),
      backgroundColor: const Color(0xFF172238),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _exportFormat = fmt),
    );
  }

  Widget _gateRow(String title, String detail, bool pass) {
    final c = pass ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          pass ? Icons.check_circle_rounded : Icons.error_rounded,
          size: 16,
          color: c,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                detail,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            pass ? 'PASS' : 'NG',
            style: TextStyle(
              color: c,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _card({
    required String title,
    required IconData icon,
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
              Icon(icon, size: 16, color: const Color(0xFF38BDF8)),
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
