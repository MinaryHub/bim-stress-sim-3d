import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/unit_converter.dart';
import '../models/structural_models.dart';

/// Non-Expert Plain-Language Structural Analysis Explainer Panel.
/// Designed so building owners, facility managers, and equipment installers can immediately
/// understand structural safety, analogies, and one-tap fixes without KDS 41 jargon.
class PlainLanguageGuidePanel extends StatefulWidget {
  final PlainLanguageReport report;
  final ObjectThresholdAssessment? primaryAssessment;
  final UnitSystem unitSystem;
  final VoidCallback? onMoveNearColumn;
  final VoidCallback? onAddSpreaderPlate;
  final VoidCallback onExportPdfReport;
  final VoidCallback onOpenEngineeringLab;
  final bool exportingPdf;
  final bool initiallyExpanded;

  const PlainLanguageGuidePanel({
    super.key,
    required this.report,
    required this.primaryAssessment,
    required this.unitSystem,
    this.onMoveNearColumn,
    this.onAddSpreaderPlate,
    required this.onExportPdfReport,
    required this.onOpenEngineeringLab,
    this.exportingPdf = false,
    this.initiallyExpanded = false,
  });

  @override
  State<PlainLanguageGuidePanel> createState() =>
      _PlainLanguageGuidePanelState();
}

class _PlainLanguageGuidePanelState extends State<PlainLanguageGuidePanel> {
  late bool _showDetails;
  bool _showGlossary = false;

  @override
  void initState() {
    super.initState();
    _showDetails = widget.initiallyExpanded;
  }

  Color _gradeColor(SimpleSafetyGrade g) => switch (g) {
        SimpleSafetyGrade.safe => const Color(0xFF10B981),
        SimpleSafetyGrade.caution => const Color(0xFFF59E0B),
        SimpleSafetyGrade.danger => const Color(0xFFEF4444),
      };

  IconData _gradeIcon(SimpleSafetyGrade g) => switch (g) {
        SimpleSafetyGrade.safe => Icons.verified_rounded,
        SimpleSafetyGrade.caution => Icons.warning_amber_rounded,
        SimpleSafetyGrade.danger => Icons.dangerous_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    final accent = _gradeColor(r.overallGrade);

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF0E172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Badge + Safety Score Circle
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: 0.16),
                  border: Border.all(color: accent, width: 2.0),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${r.safetyScore}',
                      style: TextStyle(
                        color: accent,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                    Text(
                      tr('Score', '안전점수'),
                      style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 8),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(_gradeIcon(r.overallGrade), color: accent, size: 14),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              tr(
                                'Plain-Language Verdict: ${r.overallGrade.badge}',
                                '비전문가 쉬운 판정: ${r.overallGrade.badge}',
                              ),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      r.headline,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF14213A),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              r.oneMinuteSummary,
              style: const TextStyle(
                color: Color(0xFFE2E8F0),
                fontSize: 11,
                height: 1.38,
              ),
            ),
          ),

          const SizedBox(height: 7),
          InkWell(
            onTap: () => setState(() => _showDetails = !_showDetails),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF162440),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 14,
                    color: Color(0xFF38BDF8),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _showDetails
                          ? tr(
                              'Hide Plain Analogies & Action Guide',
                              '쉬운 비유 설명 · 행동 가이드 접기',
                            )
                          : tr(
                              'Show Analogies (${r.metricCards.length}) · Action Guide · Glossary',
                              '쉬운 비유(${r.metricCards.length}개) · 행동 가이드 · 용어사전 펼치기',
                            ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    _showDetails
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                    color: const Color(0xFF38BDF8),
                  ),
                ],
              ),
            ),
          ),

          if (_showDetails) ...[
          // Metric Cards with Everyday Analogies
          const SizedBox(height: 9),
          Text(
            tr('Key Safety Indicators (Everyday Analogies)', '핵심 안전 지표 (일상 비유로 쉽게 보기)'),
            style: const TextStyle(
              color: Color(0xFF38BDF8),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          ...r.metricCards.map((card) {
            final c = _gradeColor(card.grade);
            final barVal = (card.meterPercent / 120.0).clamp(0.0, 1.0);
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFF111C33),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          card.simpleTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        card.simpleValue,
                        style: TextStyle(
                          color: c,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: barVal,
                      minHeight: 5,
                      backgroundColor: const Color(0xFF1E293B),
                      color: c,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    card.everydayAnalogy,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 10.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('Engineering Basis: ${card.technicalTerm}', '공학 근거: ${card.technicalTerm}'),
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 9.5,
                    ),
                  ),
                ],
              ),
            );
          }),

          // Concrete Action Steps
          const SizedBox(height: 6),
          Text(
            tr('Recommended Action Steps', '추천 행동 가이드 (이렇게 하시면 안전합니다)'),
            style: const TextStyle(
              color: Color(0xFF10B981),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          ...r.easyActionSteps.map(
            (step) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                step,
                style: const TextStyle(
                  color: Color(0xFFE2E8F0),
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ),
          ),

          // Quick One-Tap Fix & Report Buttons
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (widget.primaryAssessment != null &&
                  widget.onMoveNearColumn != null)
                FilledButton.tonalIcon(
                  onPressed: widget.onMoveNearColumn,
                  icon: const Icon(Icons.my_location_rounded, size: 14),
                  label: Text(
                    tr('Move Near Column', '기둥 옆 안전자리로 이동'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              if (widget.primaryAssessment != null &&
                  widget.onAddSpreaderPlate != null)
                FilledButton.tonalIcon(
                  onPressed: widget.onAddSpreaderPlate,
                  icon: const Icon(Icons.layers_rounded, size: 14),
                  label: Text(
                    tr('Add Spreader Plate (+60cm)', '하중분산 철판(+60cm) 깔기'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              FilledButton.icon(
                onPressed: widget.exportingPdf ? null : widget.onExportPdfReport,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 14),
                label: Text(
                  widget.exportingPdf
                      ? tr('Generating PDF...', 'PDF 생성 중...')
                      : tr('Export A4 PDF Report', 'A4 PDF 구조검토서 발급'),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              OutlinedButton.icon(
                onPressed: widget.onOpenEngineeringLab,
                icon: const Icon(Icons.science_outlined, size: 14),
                label: Text(
                  tr('Engineering Lab (Plate·Modal·Path)', '정밀해석실(판요소·진동·이동경로)'),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),

          // Collapsible Glossary for Beginners
          const SizedBox(height: 8),
          InkWell(
            onTap: () => setState(() => _showGlossary = !_showGlossary),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.menu_book_rounded,
                    size: 14,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr('Structural Terms Made Simple (Glossary)', '어려운 건축 구조 용어 쉽게 보기 (사전)'),
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    _showGlossary
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: const Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
          if (_showGlossary)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1020),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: r.glossary
                    .map(
                      (g) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: RichText(
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: '• ${g.term}: ',
                                style: const TextStyle(
                                  color: Color(0xFF38BDF8),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(
                                text: g.plainMeaning,
                                style: const TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Unified Commercial Engineering Lab Dialog / BottomSheet for:
/// 1. 2D Mindlin-Reissner Plate Shell Slab FEM + Floor Openings
/// 2. Modal Eigenvalue & Floor Vibration / Equipment RPM Resonance (AISC DG11)
/// 3. All-Combination Envelope (LC1~LC7)
/// 4. Equipment Rigging Moving Load Path Simulator
/// 5. 3D Section Cut, Floor Isolation, Load-to-Failure Multiplier & 2-Point Blueprint Calibration
class CommercialEngineeringLabDialog extends StatefulWidget {
  final BuildingConfig config;
  final SimulationResult currentResult;
  final PlateSlabFemResult plateResult;
  final ModalVibrationResult modalResult;
  final EnvelopeAnalysisResult? envelopeResult;
  final MovingPathAnalysisResult? movingPathResult;
  final List<SlabOpening> openings;
  final List<ObjectClearanceWarning> clearanceWarnings;
  final BlueprintCalibration calibration;
  final UnitSystem unitSystem;
  final double equipmentRpm;
  final int? isolatedFloor;
  final double sectionCutXRatio; // 0.2..1.0
  final double loadScaleMultiplier; // 0.0..1.5
  final bool asBottomSheet;

  final ValueChanged<List<SlabOpening>> onOpeningsChanged;
  final ValueChanged<double> onEquipmentRpmChanged;
  final VoidCallback onRunAllComboEnvelope;
  final VoidCallback onRunMovingPathCheck;
  final ValueChanged<LoadCombinationType> onSelectCombo;
  final ValueChanged<int?> onIsolatedFloorChanged;
  final ValueChanged<double> onSectionCutXChanged;
  final ValueChanged<double> onLoadScaleChanged;
  final ValueChanged<BlueprintCalibration> onCalibrationChanged;
  final VoidCallback onExportPdfReport;

  const CommercialEngineeringLabDialog({
    super.key,
    required this.config,
    required this.currentResult,
    required this.plateResult,
    required this.modalResult,
    required this.envelopeResult,
    required this.movingPathResult,
    required this.openings,
    required this.clearanceWarnings,
    required this.calibration,
    required this.unitSystem,
    required this.equipmentRpm,
    required this.isolatedFloor,
    required this.sectionCutXRatio,
    required this.loadScaleMultiplier,
    required this.onOpeningsChanged,
    required this.onEquipmentRpmChanged,
    required this.onRunAllComboEnvelope,
    required this.onRunMovingPathCheck,
    required this.onSelectCombo,
    required this.onIsolatedFloorChanged,
    required this.onSectionCutXChanged,
    required this.onLoadScaleChanged,
    required this.onCalibrationChanged,
    required this.onExportPdfReport,
    this.asBottomSheet = false,
  });

  @override
  State<CommercialEngineeringLabDialog> createState() =>
      _CommercialEngineeringLabDialogState();
}

class _CommercialEngineeringLabDialogState
    extends State<CommercialEngineeringLabDialog> {
  int _tab = 0; // 0: 판요소+개구부, 1: 진동·공진, 2: 전조합 포락, 3: 반입경로·3D단면

  @override
  Widget build(BuildContext context) {
    final sz = MediaQuery.of(context).size;
    final compact = sz.width < 520;

    final content = Column(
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
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF131E35),
            borderRadius: widget.asBottomSheet
                ? BorderRadius.zero
                : const BorderRadius.vertical(top: Radius.circular(14)),
            border: const Border(bottom: BorderSide(color: Color(0xFF24344F))),
          ),
          child: Row(
            children: [
              const Icon(Icons.engineering_rounded, color: Color(0xFF38BDF8), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'Commercial Engineering Lab (Plate FEM · Modal · Envelope · Path)',
                        '상용 정밀 해석실 (Plate FEM · 진동 · 포락 · 반입경로)',
                      ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      tr(
                        'Combines expert FEM code verification with plain-language safety verdicts',
                        '전문가 정밀 검증과 비전문가 쉬운 판정을 동시에 제공합니다',
                      ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: widget.onExportPdfReport,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 14),
                label: const Text('A4 PDF', style: TextStyle(fontSize: 11)),
              ),
              const SizedBox(width: 4),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),

        // Tabs
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFF0B1120),
                selectedBackgroundColor: const Color(0xFF38BDF8),
                selectedForegroundColor: const Color(0xFF0A0F1C),
                foregroundColor: const Color(0xFFCBD5E1),
                side: const BorderSide(color: Color(0xFF24344F)),
              ),
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text(
                    compact
                        ? tr('Plate', '판요소')
                        : tr('Plate·Openings', '판요소·개구부'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text(
                    compact
                        ? tr('Modal', '진동')
                        : tr('Modal·Vibration', '고유치·진동'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                ButtonSegment(
                  value: 2,
                  label: Text(
                    compact
                        ? tr('Envelope', '포락')
                        : tr('All Envelope', '전조합 포락'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                ButtonSegment(
                  value: 3,
                  label: Text(
                    compact
                        ? tr('Path·3D', '경로·3D')
                        : tr('Path·3D Cut', '반입경로·3D단면'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
        ),

        Expanded(
          child: switch (_tab) {
            0 => _buildPlateAndOpeningsTab(),
            1 => _buildModalVibrationTab(),
            2 => _buildEnvelopeTab(),
            _ => _buildMovingPathAndSectionTab(),
          },
        ),
      ],
    );

    if (widget.asBottomSheet) {
      return SafeArea(
        top: false,
        child: Container(
          height: sz.height * 0.88,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: Color(0xFF283B5E))),
          ),
          child: content,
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
        width: math.min(720.0, sz.width * 0.94),
        height: math.min(640.0, sz.height * 0.88),
        child: content,
      ),
    );
  }

  Widget _buildPlateAndOpeningsTab() {
    final p = widget.plateResult;
    final u = widget.unitSystem;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _infoBanner(
          tr(
            '2D Mindlin-Reissner Q4 Plate Shell Slab FEM Analysis',
            '2D Mindlin-Reissner Q4 판요소(Plate Shell) 슬래브 정밀 해석',
          ),
          tr(
            'Meshes the floor slab into a ${p.nx}×${p.ny} FEM grid to compute stress concentration around stairwell/elevator openings and true slab deflection.',
            '바닥판을 ${p.nx}×${p.ny} 유한요소 격자로 쪼개 계단실/엘리베이터 구멍(개구부) 주변의 힘 집중과 실제 바닥 처짐을 계산합니다.',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _kpiBox(
                tr('Plate Max Deflection (${p.floor}F)', '판요소 최대 처짐 (${p.floor}층)'),
                UnitConverter.formatDisplacement(p.maxDeflectionMm, u),
                tr(
                  'Limit ${UnitConverter.formatDisplacement(p.allowableDeflectionMm, u)}',
                  '허용 ${UnitConverter.formatDisplacement(p.allowableDeflectionMm, u)}',
                ),
                p.deflectionRatio > 1.0
                    ? const Color(0xFFEF4444)
                    : const Color(0xFF10B981),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _kpiBox(
                tr('Plate Peak Bending Stress', '판요소 최대 휨응력'),
                UnitConverter.formatStress(p.maxPlateStressMpa, u),
                p.solverLabel,
                const Color(0xFF38BDF8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Mini 2D Plate FEM Stress Contour Canvas
        Container(
          height: 185,
          decoration: BoxDecoration(
            color: const Color(0xFF070D1B),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF24344F)),
          ),
          child: CustomPaint(
            painter: _PlateFemMiniMapPainter(
              plate: p,
              openings: widget.openings,
              objects: widget.config.placedObjects
                  .where((o) => o.floor == p.floor)
                  .toList(),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                tr(
                  'Slab Openings (Stairwell · Elevator · Hatch)',
                  '바닥 개구부(계단실 · ELV · 반입구) 관리',
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () {
                final id = 'OPN-${widget.openings.length + 1}';
                final next = [
                  ...widget.openings,
                  SlabOpening(
                    id: id,
                    label: widget.openings.isEmpty
                        ? tr('Stairwell/ELV Opening', '계단실/ELV 개구부')
                        : tr('Equipment Hatch', '장비 반입구'),
                    floor: 0,
                    xM: (widget.config.totalWidthX * 0.25).clamp(2.0, 12.0),
                    yM: (widget.config.totalDepthY * 0.30).clamp(2.0, 10.0),
                    widthM: 2.6,
                    depthM: 2.4,
                  ),
                ];
                widget.onOpeningsChanged(next);
              },
              icon: const Icon(Icons.add_box_outlined, size: 15),
              label: Text(
                tr('Add Opening', '개구부 추가'),
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (widget.openings.isEmpty)
          Text(
            tr(
              'No slab openings yet. Click [Add Opening] to inspect stress concentration around stairwells or hatches.',
              '등록된 슬래브 개구부가 없습니다. [개구부 추가]를 눌러 계단실·반입구 주변 응력 집중을 확인해보세요.',
            ),
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          )
        else
          ...widget.openings.map(
            (op) => Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF131D33),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF24344F)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.crop_free_rounded, color: Color(0xFFEF4444), size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        '${op.label} • Center (${op.xM.toStringAsFixed(1)}, ${op.yM.toStringAsFixed(1)}m) • Size ${op.widthM.toStringAsFixed(1)}×${op.depthM.toStringAsFixed(1)}m',
                        '${op.label} • 중심 (${op.xM.toStringAsFixed(1)}, ${op.yM.toStringAsFixed(1)}m) • 크기 ${op.widthM.toStringAsFixed(1)}×${op.depthM.toStringAsFixed(1)}m',
                      ),
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFF94A3B8)),
                    onPressed: () {
                      widget.onOpeningsChanged(
                        widget.openings.where((o) => o.id != op.id).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildModalVibrationTab() {
    final m = widget.modalResult;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _infoBanner(
          tr(
            'Modal Eigenvalue & Floor Vibration / Resonance Check (AISC DG11)',
            '고유치(Modal) 해석 & 바닥 진동·공진 검토 (AISC DG11)',
          ),
          m.plainLanguageSummary,
          accent: m.isResonanceRisk
              ? const Color(0xFFEF4444)
              : m.passesComfortCriterion
                  ? const Color(0xFF10B981)
                  : const Color(0xFFF59E0B),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _kpiBox(
                tr('Floor Vertical Natural Freq.', '바닥 수직 고유진동수'),
                '${m.floorNaturalFreqHz.toStringAsFixed(2)} Hz',
                tr('≥5 Hz recommended', '5Hz 이상 쾌적 권장'),
                m.floorNaturalFreqHz >= 5.0
                    ? const Color(0xFF10B981)
                    : const Color(0xFFF59E0B),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _kpiBox(
                tr('Walking Peak Accel.', '보행 진동 가속도'),
                '${m.walkingPeakAccelPercentG.toStringAsFixed(3)} %g',
                tr(
                  'Limit ≤ ${m.allowableAccelPercentG.toStringAsFixed(2)} %g',
                  '허용 기준 ≤ ${m.allowableAccelPercentG.toStringAsFixed(2)} %g',
                ),
                m.passesComfortCriterion
                    ? const Color(0xFF10B981)
                    : const Color(0xFFEF4444),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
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
                  Expanded(
                    child: Text(
                      tr(
                        'Rotating Equipment RPM Resonance Simulator',
                        '회전 장비 가동 속도 (RPM) 공진 시뮬레이션',
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${widget.equipmentRpm.toStringAsFixed(0)} RPM (${(widget.equipmentRpm / 60).toStringAsFixed(1)} Hz)',
                    style: TextStyle(
                      color: m.isResonanceRisk
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF38BDF8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              Slider(
                value: widget.equipmentRpm.clamp(0.0, 2400.0),
                min: 0,
                max: 2400,
                divisions: 48,
                onChanged: widget.onEquipmentRpmChanged,
              ),
              Text(
                tr(
                  '※ Dial in chiller, pump, CNC, or AHU operating RPM to instantly detect floor resonance risk.',
                  '※ 냉동기·펌프·CNC·공조기 등 회전 기계의 RPM을 맞추면 바닥과의 공진(울림) 위험을 즉시 진단합니다.',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          tr(
            'Building Global Natural Modes (${m.solverBackend})',
            '건물 전체 고유진동 모드 (${m.solverBackend})',
          ),
          style: const TextStyle(
            color: Color(0xFF38BDF8),
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        ...m.buildingModes.map(
          (mode) => Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFF111C33),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF24344F)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Mode ${mode.modeNumber}',
                    style: const TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    mode.dominantDirection,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5),
                  ),
                ),
                Text(
                  '${mode.frequencyHz.toStringAsFixed(2)} Hz  (T=${mode.periodSec.toStringAsFixed(2)}s)',
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEnvelopeTab() {
    final env = widget.envelopeResult;
    final u = widget.unitSystem;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _infoBanner(
          tr(
            'All-Combo KDS 41 Load Envelope (LC1~LC7) Solver',
            'KDS 41 전 하중조합 자동 포락(Envelope: LC1~LC7) 해석',
          ),
          tr(
            'Evaluates all 7 load cases (service, dead, gravity, checkerboard, seismic X/Y, wind) at once to find the governing worst case.',
            '평상시·자중·활하중·체커보드·지진(X/Y)·풍하중 7가지 시나리오를 한 번에 계산해 가장 불리한 최악 조건(지배 조합)을 자동으로 찾습니다.',
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: widget.onRunAllComboEnvelope,
          icon: const Icon(Icons.bolt_rounded, size: 16),
          label: Text(
            env == null
                ? tr('Run All LC1~LC7 Envelope Analysis', 'LC1~LC7 전체 조합 일괄 해석 실행')
                : tr('Re-Run Envelope Analysis', '포락 해석 다시 실행'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        const SizedBox(height: 10),
        if (env != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (env.worstCodeRatio > 1.0
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF10B981))
                    .withValues(alpha: 0.55),
              ),
            ),
            child: Text(
              tr(
                'Governing: ${env.governingCombo.shortCode}  •  Max Ratio ${(env.worstCodeRatio * 100).toStringAsFixed(1)}%  •  Max δ ${UnitConverter.formatDisplacement(env.worstDeflectionMm, u)}  •  NG Members: ${env.totalUniqueOverstressed}',
                '지배 하중조합: ${env.governingCombo.shortCode}  •  최대 검토비 ${(env.worstCodeRatio * 100).toStringAsFixed(1)}%  •  최대 처짐 ${UnitConverter.formatDisplacement(env.worstDeflectionMm, u)}  •  총 초과 부재 ${env.totalUniqueOverstressed}개',
              ),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ...env.entries.map((e) {
            final isGov = e.shortCode == env.governingCombo.shortCode;
            final color = e.maxCodeRatio > 1.0
                ? const Color(0xFFEF4444)
                : e.maxCodeRatio > 0.85
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF10B981);
            return InkWell(
              onTap: () => widget.onSelectCombo(e.combo),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: isGov
                      ? const Color(0xFF1E2D4A)
                      : const Color(0xFF111C33),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isGov
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF24344F),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: Text(
                        '${e.shortCode}${isGov ? " ★" : ""}',
                        style: TextStyle(
                          color: isGov ? const Color(0xFF38BDF8) : Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        tr(
                          'Critical ${e.criticalMemberId} · δ=${UnitConverter.formatDisplacement(e.maxDeflectionMm, u)}',
                          '지배부재 ${e.criticalMemberId} · δ=${UnitConverter.formatDisplacement(e.maxDeflectionMm, u)}',
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFCBD5E1),
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Text(
                      '${(e.maxCodeRatio * 100).toStringAsFixed(1)}%',
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildMovingPathAndSectionTab() {
    final pathRes = widget.movingPathResult;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _infoBanner(
          tr(
            'Equipment Moving Path · 3D Section Cut · Load Scale Test',
            '장비 반입 이동경로 시뮬레이션 · 3D 단면 절단 · 임계 파괴 배율',
          ),
          tr(
            'Checks every slab bay along the rigging route from loading dock to final spot, and slices the 3D frame for interior inspection.',
            '장비를 출입구(반입구)에서 설치 자리까지 지게차·대차로 밀고 갈 때 통과하는 바닥 전체의 안전성을 검증하고, 3D 단면을 잘라 내부를 관찰합니다.',
          ),
        ),
        const SizedBox(height: 10),
        // 1. Moving Load Path Simulator
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: widget.config.placedObjects.isEmpty
                    ? null
                    : widget.onRunMovingPathCheck,
                icon: const Icon(Icons.route_rounded, size: 15),
                label: Text(
                  widget.config.placedObjects.isEmpty
                      ? tr('Place at least 1 object first', '먼저 사물을 1개 이상 배치하세요')
                      : tr('Verify Dock → Final Spot Moving Path', '반입구 → 설치위치 이동경로 안전 검증'),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ),
          ],
        ),
        if (pathRes != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (pathRes.isEntirePathSafe
                      ? const Color(0xFF10B981)
                      : const Color(0xFFEF4444))
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (pathRes.isEntirePathSafe
                        ? const Color(0xFF10B981)
                        : const Color(0xFFEF4444))
                    .withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pathRes.plainLanguageVerdict,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  pathRes.engineeringSummary,
                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
                ),
              ],
            ),
          ),
        ],
        if (widget.clearanceWarnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...widget.clearanceWarnings.map(
            (w) => Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '⚠️ ${w.message}',
                style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11),
              ),
            ),
          ),
        ],

        // 2. 3D Section Cut & Floor Isolation Controls
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF24344F)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  '3D Section Cut · Floor Isolation · Incremental Load Multiplier',
                  '3D 단면 절단(Section Cut) · 특정 층 단독 보기 · 하중 배율 시험',
                ),
                style: const TextStyle(
                  color: Color(0xFF38BDF8),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    tr('Isolate Floor:', '층 단독 보기:'),
                    style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: Text(
                              tr('All Floors', '전체 층'),
                              style: const TextStyle(fontSize: 10.5),
                            ),
                            selected: widget.isolatedFloor == null,
                            onSelected: (_) => widget.onIsolatedFloorChanged(null),
                          ),
                          const SizedBox(width: 4),
                          ...List.generate(widget.config.stories, (idx) {
                            final fl = idx + 1;
                            return Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: ChoiceChip(
                                label: Text(
                                  tr('${fl}F Only', '$fl층만'),
                                  style: const TextStyle(fontSize: 10.5),
                                ),
                                selected: widget.isolatedFloor == fl,
                                onSelected: (_) => widget.onIsolatedFloorChanged(fl),
                              ),
                            );
                          }),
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
                    tr('X-Axis 3D Section Cut:', 'X축 3D 단면 절단:'),
                    style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                  ),
                  Expanded(
                    child: Slider(
                      value: widget.sectionCutXRatio.clamp(0.25, 1.0),
                      min: 0.25,
                      max: 1.0,
                      divisions: 15,
                      onChanged: widget.onSectionCutXChanged,
                    ),
                  ),
                  Text(
                    '${(widget.sectionCutXRatio * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    tr('Load Scale Multiplier:', '임계 파괴 증분 배율:'),
                    style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                  ),
                  Expanded(
                    child: Slider(
                      value: widget.loadScaleMultiplier.clamp(0.5, 2.0),
                      min: 0.5,
                      max: 2.0,
                      divisions: 15,
                      onChanged: widget.onLoadScaleChanged,
                    ),
                  ),
                  Text(
                    '×${widget.loadScaleMultiplier.toStringAsFixed(1)}',
                    style: TextStyle(
                      color: widget.loadScaleMultiplier > 1.0
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF38BDF8),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 3. Blueprint 2-Point Scale Calibration
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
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
                  Expanded(
                    child: Text(
                      tr(
                        'Blueprint 2-Point Scale Calibration (Ref. Length)',
                        '도면 2점 축척 보정 (PDF/이미지 기준선 거리)',
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    tr(
                      'Ref = ${widget.calibration.realDistanceM.toStringAsFixed(1)}m',
                      '기준선 = ${widget.calibration.realDistanceM.toStringAsFixed(1)}m',
                    ),
                    style: const TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Slider(
                value: widget.calibration.realDistanceM.clamp(3.0, 20.0),
                min: 3.0,
                max: 20.0,
                divisions: 34,
                onChanged: (v) => widget.onCalibrationChanged(
                  widget.calibration.copyWith(
                    realDistanceM: v,
                    isCalibrated: true,
                  ),
                ),
              ),
              Text(
                tr(
                  'Calibrated Blueprint Width: ~${widget.calibration.impliedTotalWidthM.toStringAsFixed(1)} m (auto-matched to frame span)',
                  '보정된 도면 전체 폭 환산: 약 ${widget.calibration.impliedTotalWidthM.toStringAsFixed(1)} m (기준 스팬에 자동 매칭)',
                ),
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoBanner(
    String title,
    String body, {
    Color accent = const Color(0xFF38BDF8),
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: accent,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: const TextStyle(
              color: Color(0xFFE2E8F0),
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String value, String sub, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF131D33),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFF24344F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5)),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _PlateFemMiniMapPainter extends CustomPainter {
  final PlateSlabFemResult plate;
  final List<SlabOpening> openings;
  final List<PlacedObjectSpec> objects;

  _PlateFemMiniMapPainter({
    required this.plate,
    required this.openings,
    required this.objects,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pad = 16.0;
    final scale = math.min(
      (size.width - pad * 2) / plate.totalWidthX,
      (size.height - pad * 2) / plate.totalDepthY,
    );
    final ox = (size.width - plate.totalWidthX * scale) * 0.5;
    final oy = (size.height - plate.totalDepthY * scale) * 0.5;
    final cw = (plate.totalWidthX / plate.nx) * scale;
    final ch = (plate.totalDepthY / plate.ny) * scale;
    final maxS = math.max(1.0, plate.maxPlateStressMpa);

    for (int j = 0; j < plate.ny; j++) {
      for (int i = 0; i < plate.nx; i++) {
        final rect = Rect.fromLTWH(ox + i * cw, oy + j * ch, cw + 0.5, ch + 0.5);
        if (!plate.activeCellMask[j][i]) {
          canvas.drawRect(rect, Paint()..color = const Color(0xFF020617));
          canvas.drawRect(
            rect,
            Paint()
              ..color = const Color(0xFFEF4444).withValues(alpha: 0.7)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0,
          );
          continue;
        }
        final s = (plate.stressMpaGrid[j][i] +
                plate.stressMpaGrid[j][i + 1] +
                plate.stressMpaGrid[j + 1][i + 1] +
                plate.stressMpaGrid[j + 1][i]) *
            0.25;
        final t = (s / maxS).clamp(0.0, 1.0);
        final col = Color.lerp(
          const Color(0xFF0EA5E9),
          t > 0.6 ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
          t,
        )!;
        canvas.drawRect(rect, Paint()..color = col.withValues(alpha: 0.75));
      }
    }

    // Peak deflection crosshair
    final px = ox + plate.maxDeflectionXM * scale;
    final py = oy + plate.maxDeflectionYM * scale;
    canvas.drawCircle(
      Offset(px, py),
      5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Placed objects on this floor
    for (final obj in objects) {
      final rect = Rect.fromCenter(
        center: Offset(ox + obj.xM * scale, oy + obj.yM * scale),
        width: math.max(8, obj.widthM * scale),
        height: math.max(8, obj.depthM * scale),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = const Color(0xFF0F172A).withValues(alpha: 0.75)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlateFemMiniMapPainter oldDelegate) => true;
}
