import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/fiber_pmm_and_src_checker.dart';
import '../models/structural_models.dart';

/// Expert KDS 41 Member Inspector Dialog providing:
/// 1. Strain-Compatibility Fiber / H1-1 / SRC P-M Interaction Diagram with live (Mu, Pu) demand ray
/// 2. Continuous x/L Internal Force & Deflection Scrubbing Probe (BMD / SFD / δ(x))
/// 3. Traceable KDS 41 Engineering Calculation Sheet with 1-click copy
class MemberPmmAndProbeDialog extends StatefulWidget {
  final SimulationResult result;
  final MemberResult member;

  const MemberPmmAndProbeDialog({
    super.key,
    required this.result,
    required this.member,
  });

  @override
  State<MemberPmmAndProbeDialog> createState() =>
      _MemberPmmAndProbeDialogState();
}

class _MemberPmmAndProbeDialogState extends State<MemberPmmAndProbeDialog> {
  int _tab = 0;
  double _probeXi = 0.50;

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final pmm = FiberPmmAnalyzer.buildDiagramForMember(
      config: widget.result.config,
      member: m,
    );
    final sample = MemberDiagramProbe.probeAt(m, _probeXi);
    final isMobile = MediaQuery.of(context).size.width < 680;

    return Dialog(
      backgroundColor: const Color(0xFF0C1426),
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 10 : 32,
        vertical: isMobile ? 16 : 28,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF263A5E)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
              decoration: const BoxDecoration(
                color: Color(0xFF101B33),
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                border: Border(bottom: BorderSide(color: Color(0xFF1E2F4D))),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.analytics_rounded,
                    color: Color(0xFF38BDF8),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${m.tag} (${m.section.code}) — ${tr("KDS 41 P-M & Force Probe", "KDS 41 P-M 상관도 & 내력 스캐너")}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          pmm.codeClause,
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
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Color(0xFFCBD5E1), size: 19),
                  ),
                ],
              ),
            ),

            // Segmented Tabs
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: const Color(0xFF0A1020),
                  selectedBackgroundColor: const Color(0xFF0EA5E9),
                  selectedForegroundColor: Colors.white,
                  foregroundColor: const Color(0xFFCBD5E1),
                  side: const BorderSide(color: Color(0xFF24344F)),
                ),
                segments: [
                  ButtonSegment(
                    value: 0,
                    icon: const Icon(Icons.timeline_rounded, size: 14),
                    label: Text(
                      tr('P-M Curve', 'P-M 상관도'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  ButtonSegment(
                    value: 1,
                    icon: const Icon(Icons.linear_scale_rounded, size: 14),
                    label: Text(
                      tr('Force Probe', '내력 스캐너'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  ButtonSegment(
                    value: 2,
                    icon: const Icon(Icons.description_outlined, size: 14),
                    label: Text(
                      tr('Calc Sheet', '상세 계산서'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),

            Expanded(
              child: switch (_tab) {
                0 => _buildPmmTab(pmm, m),
                1 => _buildProbeTab(m, sample),
                _ => _buildCalcSheetTab(m),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPmmTab(PmmInteractionDiagram pmm, MemberResult m) {
    final safe = m.codeRatio <= 1.0;
    final statusColor = safe
        ? (m.codeRatio > 0.80 ? const Color(0xFFF59E0B) : const Color(0xFF10B981))
        : const Color(0xFFEF4444);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          height: 290,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF080E1C),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF1E2F4D)),
          ),
          child: CustomPaint(
            key: const Key('pmmInteractionChart'),
            painter: _PmmCurvePainter(diagram: pmm),
            size: Size.infinite,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _kpiTile(
              tr('Demand (Mu, Pu)', '작용 내력 (Mu, Pu)'),
              '${pmm.demandMomentKNm.toStringAsFixed(1)} kN·m / ${pmm.demandAxialKN.toStringAsFixed(0)} kN',
              const Color(0xFF38BDF8),
            ),
            _kpiTile(
              tr('Design Capacity φMn(Pu)', '축력 반영 설계휨강도 φMn'),
              '${pmm.phiMnAtPuKNm.toStringAsFixed(1)} kN·m (φPn,max ${pmm.phiPnMaxKN.toStringAsFixed(0)} kN)',
              const Color(0xFF10B981),
            ),
            _kpiTile(
              tr('Governing Utilization', '지배 검토비 (Code Ratio)'),
              '${(m.codeRatio * 100).toStringAsFixed(1)}% (${m.codeCheck.governingMode})',
              statusColor,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr(
            'Solid green envelope = Design Strength (φMn, φPn) • Dashed slate = Nominal (Mn, Pn) • Cyan/Red dot = Factored Demand (Mu, Pu).',
            '실선 녹색 영역 = KDS 설계강도(φMn, φPn) • 점선 = 공칭강도(Mn, Pn) • 원형 점 = 현재 계수하중 작용점(Mu, Pu).',
          ),
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildProbeTab(MemberResult m, MemberStationSample sample) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          height: 235,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF080E1C),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF1E2F4D)),
          ),
          child: CustomPaint(
            key: const Key('memberProbeChart'),
            painter: _MemberProbeDiagramPainter(
              member: m,
              probeXi: _probeXi,
            ),
            size: Size.infinite,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF111C33),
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
                        'Scrub Station x = ${sample.xM.toStringAsFixed(2)} m (${(sample.xi * 100).toStringAsFixed(0)}% of L = ${m.lengthM.toStringAsFixed(2)} m)',
                        '부재 위치 스캔 x = ${sample.xM.toStringAsFixed(2)} m (전체 길이 ${m.lengthM.toStringAsFixed(2)} m 중 ${(sample.xi * 100).toStringAsFixed(0)}%)',
                      ),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              Slider(
                key: const Key('memberProbeSlider'),
                value: _probeXi,
                min: 0.0,
                max: 1.0,
                divisions: 100,
                activeColor: const Color(0xFF38BDF8),
                onChanged: (v) => setState(() => _probeXi = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _kpiTile(
              tr('Bending M(x)', '휨모멘트 M(x)'),
              '${sample.momentKNm.toStringAsFixed(2)} kN·m',
              const Color(0xFFE879F9),
            ),
            _kpiTile(
              tr('Shear V(x)', '전단력 V(x)'),
              '${sample.shearKN.toStringAsFixed(2)} kN',
              const Color(0xFF34D399),
            ),
            _kpiTile(
              tr('Axial N(x)', '축력 N(x)'),
              '${sample.axialKN.toStringAsFixed(2)} kN',
              const Color(0xFF38BDF8),
            ),
            _kpiTile(
              tr('Local Deflection δ(x)', '국부 처짐 δ(x)'),
              '${sample.deflectionMm.toStringAsFixed(2)} mm',
              const Color(0xFFFBBF24),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCalcSheetTab(MemberResult m) {
    final sheet = MemberDiagramProbe.generateTraceableCalculationSheet(
      widget.result,
      focusMember: m,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FilledButton.tonalIcon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: sheet));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        tr(
                          'KDS 41 Calculation Sheet copied to clipboard.',
                          'KDS 41 상세 구조계산서가 클립보드에 복사되었습니다.',
                        ),
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 14),
                label: Text(
                  tr('Copy Markdown Sheet', '계산서 텍스트 복사'),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 4, 14, 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF080E1C),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF1E2F4D)),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                sheet,
                style: const TextStyle(
                  color: Color(0xFFE2E8F0),
                  fontSize: 11.5,
                  height: 1.45,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _kpiTile(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF111C33),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PmmCurvePainter extends CustomPainter {
  final PmmInteractionDiagram diagram;
  const _PmmCurvePainter({required this.diagram});

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 54.0;
    const padR = 18.0;
    const padT = 16.0;
    const padB = 30.0;
    final plotW = math.max(40.0, size.width - padL - padR);
    final plotH = math.max(40.0, size.height - padT - padB);

    final maxM = math.max(diagram.maxCurveMomentKNm * 1.12, 10.0);
    final maxP = math.max(diagram.maxCurveAxialKN * 1.10, 50.0);
    double minP = 0.0;
    for (final pt in diagram.nominalCurve) {
      if (pt.axialKN < minP) minP = pt.axialKN;
    }
    minP = math.min(minP * 1.10, -maxP * 0.15);
    final pSpan = math.max(maxP - minP, 10.0);

    Offset toScreen(double m, double p) {
      final x = padL + (m.clamp(0.0, maxM) / maxM) * plotW;
      final y = padT + ((maxP - p.clamp(minP, maxP)) / pSpan) * plotH;
      return Offset(x, y);
    }

    // Grid & axes
    final gridPaint = Paint()
      ..color = const Color(0xFF1E293B)
      ..strokeWidth = 1.0;
    for (int i = 0; i <= 4; i++) {
      final x = padL + plotW * (i / 4.0);
      canvas.drawLine(Offset(x, padT), Offset(x, padT + plotH), gridPaint);
      final mVal = maxM * (i / 4.0);
      _drawText(
        canvas,
        mVal.toStringAsFixed(0),
        Offset(x - 12, padT + plotH + 6),
        const Color(0xFF64748B),
        9.5,
      );
    }
    final zeroY = toScreen(0, 0).dy;
    canvas.drawLine(
      Offset(padL, zeroY),
      Offset(padL + plotW, zeroY),
      Paint()
        ..color = const Color(0xFF475569)
        ..strokeWidth = 1.2,
    );
    canvas.drawLine(
      Offset(padL, padT),
      Offset(padL, padT + plotH),
      Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 1.3,
    );

    // Nominal curve (dashed)
    if (diagram.nominalCurve.length >= 2) {
      final nomPaint = Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      final nomPath = Path();
      final first = toScreen(
        diagram.nominalCurve.first.momentKNm,
        diagram.nominalCurve.first.axialKN,
      );
      nomPath.moveTo(first.dx, first.dy);
      for (int i = 1; i < diagram.nominalCurve.length; i++) {
        final p = toScreen(
          diagram.nominalCurve[i].momentKNm,
          diagram.nominalCurve[i].axialKN,
        );
        nomPath.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(nomPath, nomPaint);
    }

    // Design curve (φMn, φPn) filled + solid green stroke
    if (diagram.designCurve.length >= 2) {
      final fillPath = Path();
      final strokePath = Path();
      final startAxis = toScreen(0, diagram.designCurve.first.axialKN);
      fillPath.moveTo(startAxis.dx, startAxis.dy);
      final first = toScreen(
        diagram.designCurve.first.momentKNm,
        diagram.designCurve.first.axialKN,
      );
      fillPath.lineTo(first.dx, first.dy);
      strokePath.moveTo(first.dx, first.dy);
      for (int i = 1; i < diagram.designCurve.length; i++) {
        final p = toScreen(
          diagram.designCurve[i].momentKNm,
          diagram.designCurve[i].axialKN,
        );
        fillPath.lineTo(p.dx, p.dy);
        strokePath.lineTo(p.dx, p.dy);
      }
      final endAxis = toScreen(0, diagram.designCurve.last.axialKN);
      fillPath.lineTo(endAxis.dx, endAxis.dy);
      fillPath.close();

      canvas.drawPath(
        fillPath,
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        strokePath,
        Paint()
          ..color = const Color(0xFF10B981)
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke,
      );
    }

    // Demand ray & point (Mu, Pu)
    final origin = toScreen(0, 0);
    final demandPt = toScreen(diagram.demandMomentKNm, diagram.demandAxialKN);
    final ptColor = diagram.isSafe
        ? const Color(0xFF38BDF8)
        : const Color(0xFFEF4444);

    canvas.drawLine(
      origin,
      demandPt,
      Paint()
        ..color = ptColor.withValues(alpha: 0.75)
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(demandPt, 5.5, Paint()..color = ptColor);
    canvas.drawCircle(
      demandPt,
      5.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Axis labels
    _drawText(
      canvas,
      'P (kN)',
      const Offset(8, 12),
      const Color(0xFFCBD5E1),
      10,
      bold: true,
    );
    _drawText(
      canvas,
      'φPn,max=${diagram.phiPnMaxKN.toStringAsFixed(0)}',
      Offset(padL + 6, toScreen(0, diagram.phiPnMaxKN).dy - 14),
      const Color(0xFF34D399),
      9.5,
    );
    _drawText(
      canvas,
      'M (kN·m)',
      Offset(padL + plotW - 48, padT + plotH + 16),
      const Color(0xFFCBD5E1),
      10,
      bold: true,
    );
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset pos,
    Color color,
    double fontSize, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontFamily: 'Roboto',
          fontFamilyFallback: const [
            'Noto Sans KR',
            'Malgun Gothic',
            'Apple SD Gothic Neo',
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _PmmCurvePainter oldDelegate) => true;
}

class _MemberProbeDiagramPainter extends CustomPainter {
  final MemberResult member;
  final double probeXi;

  const _MemberProbeDiagramPainter({
    required this.member,
    required this.probeXi,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 18.0;
    const padR = 18.0;
    const padT = 18.0;
    const padB = 22.0;
    final w = math.max(40.0, size.width - padL - padR);
    final h = math.max(40.0, size.height - padT - padB);
    final midY = padT + h * 0.50;

    // Member baseline
    canvas.drawLine(
      Offset(padL, midY),
      Offset(padL + w, midY),
      Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 2.0,
    );

    void drawSeries(List<double> values, Color color, double scaleMax) {
      if (values.length < 2) return;
      final path = Path();
      for (int i = 0; i < values.length; i++) {
        final t = i / (values.length - 1);
        final x = padL + t * w;
        final norm = (values[i] / math.max(scaleMax, 1e-3)).clamp(-1.0, 1.0);
        final y = midY - norm * (h * 0.42);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke,
      );
    }

    final maxM = member.momentDiagramKNm.fold<double>(
      1.0,
      (m, v) => math.max(m, v.abs()),
    );
    final maxV = member.shearDiagramKN.fold<double>(
      1.0,
      (m, v) => math.max(m, v.abs()),
    );

    drawSeries(member.shearDiagramKN, const Color(0xFF34D399), maxV);
    drawSeries(member.momentDiagramKNm, const Color(0xFFE879F9), maxM);

    // Vertical probe scrubber line
    final px = padL + probeXi.clamp(0.0, 1.0) * w;
    canvas.drawLine(
      Offset(px, padT),
      Offset(px, padT + h),
      Paint()
        ..color = const Color(0xFF38BDF8)
        ..strokeWidth = 1.8,
    );
    canvas.drawCircle(
      Offset(px, midY),
      4.5,
      Paint()..color = const Color(0xFF38BDF8),
    );
  }

  @override
  bool shouldRepaint(covariant _MemberProbeDiagramPainter oldDelegate) =>
      oldDelegate.probeXi != probeXi || oldDelegate.member.id != member.id;
}
