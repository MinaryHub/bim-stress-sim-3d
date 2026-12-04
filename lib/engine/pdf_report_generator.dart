import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'version_manager.dart';

/// Pure-Dart zero-dependency ISO 32000-1 Commercial A4 Multi-Page PDF Report Generator.
/// Produces a valid, printable engineering structural safety certificate with:
/// - Page 1: Executive Certification Cover, Safety Score, Building/Blueprint Specs,
///           Vector KDS 41 Utilization Bar Chart, Placed Object Threshold Table & Sign-off Block
/// - Page 2: Vector 2D Floor Plan Stress Map (Plate Shell FEM + Openings + Moving Load Path),
///           All-Combo Envelope Matrix (LC1~LC7), Modal Vibration & Plain-Language Verdict.
class CommercialPdfReportGenerator {
  static Uint8List generateReportBytes({
    required SimulationResult result,
    required List<ObjectThresholdAssessment> objectAssessments,
    required PlainLanguageReport plainReport,
    PlateSlabFemResult? plateResult,
    ModalVibrationResult? modalResult,
    EnvelopeAnalysisResult? envelopeResult,
    MovingPathAnalysisResult? movingPathResult,
    List<SlabOpening> openings = const [],
    String authorName = 'Structural Engineer',
    String reviewerName = 'BIM QA/QC Reviewer',
  }) {
    final page1Stream = _buildPage1Stream(
      result: result,
      objectAssessments: objectAssessments,
      plainReport: plainReport,
      plateResult: plateResult,
      modalResult: modalResult,
      envelopeResult: envelopeResult,
      authorName: authorName,
      reviewerName: reviewerName,
    );

    final page2Stream = _buildPage2Stream(
      result: result,
      objectAssessments: objectAssessments,
      plateResult: plateResult,
      modalResult: modalResult,
      envelopeResult: envelopeResult,
      movingPathResult: movingPathResult,
      openings: openings,
    );

    return _assemblePdfDocument([page1Stream, page2Stream]);
  }

  static String _buildPage1Stream({
    required SimulationResult result,
    required List<ObjectThresholdAssessment> objectAssessments,
    required PlainLanguageReport plainReport,
    PlateSlabFemResult? plateResult,
    ModalVibrationResult? modalResult,
    EnvelopeAnalysisResult? envelopeResult,
    required String authorName,
    required String reviewerName,
  }) {
    final b = StringBuffer();
    // Page size: A4 (595 x 842 pt)
    // Header Banner
    b.writeln('0.06 0.10 0.19 rg 0 772 595 70 re f');
    b.writeln('0.22 0.74 0.97 rg 0 770 595 2 re f');
    _text(b, 36, 812, 16, 'BIM StressSim 3D - Structural Safety Report', bold: true, r: 1, g: 1, bl: 1);
    _text(
      b,
      36,
      792,
      9.5,
      'KDS 41 3D FEM + Mindlin-Reissner Plate Shell + Modal Vibration Certification  |  v${AppVersionInfo.currentVersion}',
      r: 0.75,
      g: 0.85,
      bl: 0.95,
    );
    final nowStr = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    _text(b, 430, 812, 8.5, 'Date: $nowStr', r: 0.80, g: 0.88, bl: 0.96);
    _text(b, 430, 798, 8.5, 'Engine: ${result.solverEngineLabel}', r: 0.56, g: 0.84, bl: 0.98);

    // Executive Verdict Box (Traffic Light Grade + Score)
    final isSafe = plainReport.overallGrade == SimpleSafetyGrade.safe;
    final isCaution = plainReport.overallGrade == SimpleSafetyGrade.caution;
    final boxR = isSafe ? 0.90 : (isCaution ? 0.99 : 0.99);
    final boxG = isSafe ? 0.98 : (isCaution ? 0.96 : 0.91);
    final boxB = isSafe ? 0.94 : (isCaution ? 0.86 : 0.91);
    final accR = isSafe ? 0.06 : (isCaution ? 0.85 : 0.86);
    final accG = isSafe ? 0.62 : (isCaution ? 0.52 : 0.15);
    final accB = isSafe ? 0.44 : (isCaution ? 0.05 : 0.15);

    b.writeln('$boxR $boxG $boxB rg 36 692 523 64 re f');
    b.writeln('$accR $accG $accB rg 36 692 6 64 re f');
    final gradeText = isSafe ? 'PASS (SAFE)' : (isCaution ? 'CAUTION (NEAR LIMIT)' : 'FAIL (RETROFIT REQUIRED)');
    _text(b, 52, 738, 12.5, 'EXECUTIVE VERDICT: $gradeText   |   SAFETY SCORE: ${plainReport.safetyScore} / 100', bold: true, r: accR, g: accG, bl: accB);
    final worstRatio = envelopeResult?.worstCodeRatio ?? result.maxCodeRatio;
    _text(
      b,
      52,
      720,
      9.2,
      'Governing KDS 41 Utilization: ${(worstRatio * 100).toStringAsFixed(1)}%  |  Max Deflection: ${result.maxDeflectionMm.toStringAsFixed(2)} mm  |  Max Story Drift: 1/${(1.0 / math.max(1e-5, result.qaQc.maxDriftRatio)).toStringAsFixed(0)}',
      r: 0.12,
      g: 0.16,
      bl: 0.24,
    );
    _text(
      b,
      52,
      705,
      8.8,
      'Equilibrium Check (Gate 1): ${result.qaQc.equilibriumErrorPercent.toStringAsFixed(4)}% error  |  Overstressed Members: ${result.qaQc.overstressedMemberCount}',
      r: 0.22,
      g: 0.28,
      bl: 0.36,
    );

    // Section 1: Building & Structural Specification Table
    double y = 668;
    _sectionHeader(b, 36, y, '1. BUILDING & STRUCTURAL PARAMETERS');
    y -= 18;
    final cfg = result.config;
    final rows = [
      ('Model / System', '${_asciiSafe(cfg.name)}  (${cfg.system.name.toUpperCase()})', 'Stories / Plan', '${cfg.stories}F  |  ${cfg.totalWidthX.toStringAsFixed(1)}m x ${cfg.totalDepthY.toStringAsFixed(1)}m'),
      ('Material Grade', '${cfg.material.code} (E=${cfg.material.elasticModulusMPa.toStringAsFixed(0)} MPa)', 'Slab Thickness', '${cfg.slabThicknessMm.toStringAsFixed(0)} mm'),
      ('Column Section', cfg.columnSection.label, 'Beam Section', cfg.beamXSection.label),
      ('Design Live Load', '${cfg.liveLoadKNm2.toStringAsFixed(1)} kN/m2  (SDL ${cfg.sdlKNm2.toStringAsFixed(1)})', 'Active Combo', cfg.loadCombination.label.split(':').first),
      ('Core Shear Wall', cfg.shearWalls.isNotEmpty ? 'Enabled (${cfg.shearWalls.length} walls, t=${cfg.shearWalls.first.thicknessMm.toStringAsFixed(0)}mm)' : 'Disabled', 'P-Delta Effect', cfg.lateralConfig.enablePDelta ? 'Enabled (2nd-Order)' : '1st-Order'),
    ];
    for (int i = 0; i < rows.length; i++) {
      if (i % 2 == 0) {
        b.writeln('0.96 0.97 0.99 rg 36 ${y - 4} 523 16 re f');
      }
      _text(b, 42, y, 8.5, rows[i].$1, bold: true, r: 0.25, g: 0.32, bl: 0.42);
      _text(b, 132, y, 8.5, _asciiSafe(rows[i].$2), r: 0.08, g: 0.12, bl: 0.20);
      _text(b, 316, y, 8.5, rows[i].$3, bold: true, r: 0.25, g: 0.32, bl: 0.42);
      _text(b, 404, y, 8.5, _asciiSafe(rows[i].$4), r: 0.08, g: 0.12, bl: 0.20);
      y -= 17;
    }

    // Section 2: Placed Heavy Objects & Threshold Proximity Table
    y -= 14;
    _sectionHeader(b, 36, y, '2. SPECIFIC-FLOOR PLACED OBJECTS & KDS 41 THRESHOLD PROXIMITY');
    y -= 18;
    if (objectAssessments.isEmpty) {
      _text(b, 42, y, 8.8, 'No specific heavy objects placed on floors. Baseline building gravity/lateral loads evaluated.', r: 0.35, g: 0.40, bl: 0.48);
      y -= 20;
    } else {
      b.writeln('0.12 0.18 0.30 rg 36 ${y - 4} 523 16 re f');
      _text(b, 40, y, 8.0, 'ID / Floor', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 118, y, 8.0, 'Weight / Size (m)', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 232, y, 8.0, 'Punching', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 290, y, 8.0, 'Slab / Beam', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 372, y, 8.0, 'Threshold %', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 444, y, 8.0, 'Max Allow (kg)', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 515, y, 8.0, 'Status', bold: true, r: 1, g: 1, bl: 1);
      y -= 17;

      for (final a in objectAssessments.take(5)) {
        final o = a.object;
        final st = a.proximityPercent > 100
            ? 'FAIL'
            : (a.proximityPercent > 85 ? 'WARN' : 'PASS');
        final sr = st == 'FAIL' ? 0.85 : (st == 'WARN' ? 0.82 : 0.05);
        final sg = st == 'FAIL' ? 0.14 : (st == 'WARN' ? 0.50 : 0.58);
        final sb = st == 'FAIL' ? 0.14 : (st == 'WARN' ? 0.06 : 0.38);
        b.writeln('0.97 0.98 0.99 rg 36 ${y - 4} 523 16 re f');
        _text(b, 40, y, 8.0, '${o.id} (${o.floor}F)', r: 0.1, g: 0.14, bl: 0.22);
        _text(b, 118, y, 8.0, '${o.weightKg.toStringAsFixed(0)}kg  ${o.widthM.toStringAsFixed(1)}x${o.depthM.toStringAsFixed(1)}m', r: 0.1, g: 0.14, bl: 0.22);
        _text(b, 232, y, 8.0, '${(a.punchingShearRatio * 100).toStringAsFixed(0)}%', r: 0.1, g: 0.14, bl: 0.22);
        _text(b, 290, y, 8.0, '${(a.slabStressRatio * 100).toStringAsFixed(0)}% / ${(a.supportingBeamRatioAfter * 100).toStringAsFixed(0)}%', r: 0.1, g: 0.14, bl: 0.22);
        _text(b, 372, y, 8.2, '${a.proximityPercent.toStringAsFixed(1)}%', bold: true, r: sr, g: sg, bl: sb);
        _text(b, 444, y, 8.0, '${a.allowableMaxWeightKg.toStringAsFixed(0)} kg', r: 0.1, g: 0.14, bl: 0.22);
        _text(b, 515, y, 8.0, st, bold: true, r: sr, g: sg, bl: sb);
        y -= 17;
      }
    }

    // Section 3: Vector Bar Chart of Key Structural Ratios (Limit = 100%)
    y -= 14;
    _sectionHeader(b, 36, y, '3. STRUCTURAL UTILIZATION METERS (KDS 41 LIMIT = 100%)');
    y -= 20;
    final pObj = objectAssessments.isNotEmpty ? objectAssessments.first : null;
    final bars = <(String, double)>[
      ('Global Frame KDS 41 Ratio', result.maxCodeRatio * 100.0),
      if (pObj != null) ('Slab Punching Shear (b0)', pObj.punchingShearRatio * 100.0),
      if (pObj != null) ('Slab Bending Stress', pObj.slabStressRatio * 100.0),
      if (plateResult != null) ('Plate Shell FEM Deflection', plateResult.deflectionRatio * 100.0),
      if (modalResult != null)
        ('Floor Vibration (ap/g vs Limit)', (modalResult.walkingPeakAccelPercentG / math.max(0.05, modalResult.allowableAccelPercentG)) * 100.0),
    ];

    const chartX = 200.0;
    const chartW = 300.0; // 100% = 225pt, 133% = 300pt
    const limitX = chartX + chartW * 0.75;
    final chartTop = y + 10;
    final chartBottom = y - bars.length * 22.0 + 12;
    // 100% red dashed reference line
    b.writeln('0.85 0.15 0.15 RG 1.0 w [3 2] 0 d $limitX $chartTop m $limitX $chartBottom l S [] 0 d');
    _text(b, limitX - 18, chartTop + 4, 7.2, '100% LIMIT', bold: true, r: 0.85, g: 0.15, bl: 0.15);

    for (final bar in bars) {
      _text(b, 42, y, 8.3, bar.$1, r: 0.15, g: 0.20, bl: 0.30);
      b.writeln('0.92 0.94 0.97 rg $chartX ${y - 2} $chartW 11 re f');
      final frac = (bar.$2 / 133.3).clamp(0.0, 1.0);
      final br = bar.$2 > 100 ? 0.88 : (bar.$2 > 82 ? 0.90 : 0.08);
      final bg = bar.$2 > 100 ? 0.16 : (bar.$2 > 82 ? 0.56 : 0.66);
      final bb = bar.$2 > 100 ? 0.16 : (bar.$2 > 82 ? 0.08 : 0.45);
      b.writeln('$br $bg $bb rg $chartX ${y - 2} ${(chartW * frac).toStringAsFixed(1)} 11 re f');
      _text(b, chartX + chartW + 8, y, 8.2, '${bar.$2.toStringAsFixed(1)}%', bold: true, r: br, g: bg, bl: bb);
      y -= 22;
    }

    // Section 4: KDS 41 Calculation Formula Basis & Engineer Sign-Off Block
    y = math.min(y - 16, 210.0);
    _sectionHeader(b, 36, y, '4. KDS 41 CODE BASIS & ENGINEERING SIGN-OFF');
    y -= 16;
    _text(b, 42, y, 8.0, '- KDS 41 20 00 RC Punching Shear: phi*Vc = 0.75 * 0.33 * sqrt(fck) * b0 * d  (b0 = 2*(w+d_eff) + 2*(D+d_eff))', r: 0.22, g: 0.28, bl: 0.36);
    y -= 13;
    _text(b, 42, y, 8.0, '- Mindlin-Reissner Q4 Plate Shell FEM: Selective Reduced Integration (2x2 Bending + 1x1 Shear), Openings Modeled', r: 0.22, g: 0.28, bl: 0.36);
    y -= 13;
    _text(b, 42, y, 8.0, '- AISC DG11 / KDS 41 Floor Vibration: f_n = 18/sqrt(delta_mm), ap/g = P0*exp(-0.35*fn)/(beta*W)', r: 0.22, g: 0.28, bl: 0.36);

    // Stamp / Sign-off table at bottom of Page 1
    b.writeln('0.70 0.75 0.82 RG 0.8 w 36 52 523 64 re S');
    b.writeln('210 52 m 210 116 l S 385 52 m 385 116 l S');
    _text(b, 44, 102, 8.0, 'PREPARED BY (STRUCTURAL ENGINEER)', bold: true, r: 0.25, g: 0.32, bl: 0.42);
    _text(b, 44, 82, 9.0, _asciiSafe(authorName), r: 0.1, g: 0.14, bl: 0.22);
    _text(b, 44, 62, 7.5, 'Signature / Stamp: ___________________', r: 0.45, g: 0.50, bl: 0.58);

    _text(b, 218, 102, 8.0, 'CHECKED BY (BIM QA/QC REVIEWER)', bold: true, r: 0.25, g: 0.32, bl: 0.42);
    _text(b, 218, 82, 9.0, _asciiSafe(reviewerName), r: 0.1, g: 0.14, bl: 0.22);
    _text(b, 218, 62, 7.5, 'Signature / Stamp: ___________________', r: 0.45, g: 0.50, bl: 0.58);

    _text(b, 393, 102, 8.0, 'PROJECT CERTIFICATION', bold: true, r: 0.25, g: 0.32, bl: 0.42);
    _text(b, 393, 82, 9.0, 'Grade: $gradeText', bold: true, r: accR, g: accG, bl: accB);
    _text(b, 393, 62, 7.5, 'BIM StressSim 3D v${AppVersionInfo.currentVersion}  |  Page 1 of 2', r: 0.45, g: 0.50, bl: 0.58);

    return b.toString();
  }

  static String _buildPage2Stream({
    required SimulationResult result,
    required List<ObjectThresholdAssessment> objectAssessments,
    PlateSlabFemResult? plateResult,
    ModalVibrationResult? modalResult,
    EnvelopeAnalysisResult? envelopeResult,
    MovingPathAnalysisResult? movingPathResult,
    required List<SlabOpening> openings,
  }) {
    final b = StringBuffer();
    b.writeln('0.06 0.10 0.19 rg 0 792 595 50 re f');
    _text(b, 36, 814, 13.5, 'BIM StressSim 3D - Floor Plate FEM, Envelope & Vibration Appendix', bold: true, r: 1, g: 1, bl: 1);
    _text(b, 495, 814, 8.5, 'Page 2 of 2', r: 0.78, g: 0.86, bl: 0.94);

    // 1. Vector 2D Floor Plate Stress Heatmap Diagram
    _sectionHeader(b, 36, 766, '5. VECTOR 2D FLOOR PLATE SHELL FEM MAP (STRESS CONTOUR & MOVING PATH)');
    const mapX = 48.0;
    const mapY = 472.0;
    const mapW = 500.0;
    const mapH = 266.0;
    b.writeln('0.05 0.08 0.15 rg $mapX $mapY $mapW $mapH re f');

    final cfg = result.config;
    final scale = math.min((mapW - 40) / cfg.totalWidthX, (mapH - 40) / cfg.totalDepthY);
    final ox = mapX + (mapW - cfg.totalWidthX * scale) * 0.5;
    final oy = mapY + (mapH - cfg.totalDepthY * scale) * 0.5;

    // Draw Plate FEM heatmap cells
    if (plateResult != null) {
      final cw = (cfg.totalWidthX / plateResult.nx) * scale;
      final ch = (cfg.totalDepthY / plateResult.ny) * scale;
      final maxS = math.max(1.0, plateResult.maxPlateStressMpa);
      for (int j = 0; j < plateResult.ny; j++) {
        for (int i = 0; i < plateResult.nx; i++) {
          final cx = ox + i * cw;
          final cy = oy + j * ch;
          if (!plateResult.activeCellMask[j][i]) {
            // Opening void
            b.writeln('0.03 0.05 0.09 rg ${cx.toStringAsFixed(1)} ${cy.toStringAsFixed(1)} ${cw.toStringAsFixed(1)} ${ch.toStringAsFixed(1)} re f');
            continue;
          }
          final avgS = (plateResult.stressMpaGrid[j][i] +
                  plateResult.stressMpaGrid[j][i + 1] +
                  plateResult.stressMpaGrid[j + 1][i + 1] +
                  plateResult.stressMpaGrid[j + 1][i]) *
              0.25;
          final t = (avgS / maxS).clamp(0.0, 1.0);
          final col = _heatRgb(t);
          b.writeln('${col.$1} ${col.$2} ${col.$3} rg ${cx.toStringAsFixed(1)} ${cy.toStringAsFixed(1)} ${cw.toStringAsFixed(1)} ${ch.toStringAsFixed(1)} re f');
        }
      }
    }

    // Draw structural grid lines & columns
    b.writeln('0.70 0.80 0.92 RG 0.6 w');
    for (final gx in cfg.gridX) {
      final px = ox + gx * scale;
      b.writeln('${px.toStringAsFixed(1)} ${oy.toStringAsFixed(1)} m ${px.toStringAsFixed(1)} ${(oy + cfg.totalDepthY * scale).toStringAsFixed(1)} l S');
    }
    for (final gy in cfg.gridY) {
      final py = oy + gy * scale;
      b.writeln('${ox.toStringAsFixed(1)} ${py.toStringAsFixed(1)} m ${(ox + cfg.totalWidthX * scale).toStringAsFixed(1)} ${py.toStringAsFixed(1)} l S');
    }
    b.writeln('0.95 0.98 1.0 rg');
    for (final gx in cfg.gridX) {
      for (final gy in cfg.gridY) {
        final px = ox + gx * scale;
        final py = oy + gy * scale;
        b.writeln('${(px - 3).toStringAsFixed(1)} ${(py - 3).toStringAsFixed(1)} 6 6 re f');
      }
    }

    // Draw Openings
    for (final op in openings) {
      final rx = ox + (op.xM - op.widthM * 0.5) * scale;
      final ry = oy + (op.yM - op.depthM * 0.5) * scale;
      final rw = op.widthM * scale;
      final rh = op.depthM * scale;
      b.writeln('0.95 0.35 0.35 RG 1.2 w ${rx.toStringAsFixed(1)} ${ry.toStringAsFixed(1)} ${rw.toStringAsFixed(1)} ${rh.toStringAsFixed(1)} re S');
      b.writeln('${rx.toStringAsFixed(1)} ${ry.toStringAsFixed(1)} m ${(rx + rw).toStringAsFixed(1)} ${(ry + rh).toStringAsFixed(1)} l S');
    }

    // Draw Moving Load Path
    if (movingPathResult != null && movingPathResult.steps.length >= 2) {
      b.writeln('0.98 0.80 0.15 RG 2.0 w');
      final first = movingPathResult.steps.first;
      b.writeln('${(ox + first.xM * scale).toStringAsFixed(1)} ${(oy + first.yM * scale).toStringAsFixed(1)} m');
      for (final st in movingPathResult.steps.skip(1)) {
        b.writeln('${(ox + st.xM * scale).toStringAsFixed(1)} ${(oy + st.yM * scale).toStringAsFixed(1)} l');
      }
      b.writeln('S');
    }

    // Draw Placed Objects
    for (final a in objectAssessments) {
      final o = a.object;
      final rx = ox + (o.xM - o.widthM * 0.5) * scale;
      final ry = oy + (o.yM - o.depthM * 0.5) * scale;
      final rw = math.max(8.0, o.widthM * scale);
      final rh = math.max(8.0, o.depthM * scale);
      b.writeln('1 1 1 RG 1.4 w 0.15 0.25 0.45 rg ${rx.toStringAsFixed(1)} ${ry.toStringAsFixed(1)} ${rw.toStringAsFixed(1)} ${rh.toStringAsFixed(1)} re B');
      _text(b, rx + 2, ry + rh * 0.5 - 3, 7.0, '${o.id} ${(o.weightKg / 1000).toStringAsFixed(1)}t', bold: true, r: 1, g: 1, bl: 1);
    }

    if (plateResult != null) {
      _text(
        b,
        mapX + 10,
        mapY + 6,
        7.8,
        'Plate FEM (${plateResult.floor}F, ${plateResult.nx}x${plateResult.ny} Q4): Max w = ${plateResult.maxDeflectionMm.toStringAsFixed(2)} mm | Max Stress = ${plateResult.maxPlateStressMpa.toStringAsFixed(2)} MPa | Openings: ${plateResult.openingCount}',
        r: 0.85,
        g: 0.92,
        bl: 1.0,
      );
    }

    // 2. All-Combination Envelope Table (LC1..LC7)
    double y = 446;
    _sectionHeader(b, 36, y, '6. KDS 41 ALL-COMBINATION ENVELOPE MATRIX (LC1 ~ LC7)');
    y -= 18;
    if (envelopeResult != null) {
      b.writeln('0.12 0.18 0.30 rg 36 ${y - 4} 523 15 re f');
      _text(b, 42, y, 8.0, 'Combo', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 130, y, 8.0, 'Max KDS Ratio', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 230, y, 8.0, 'Max Deflection', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 330, y, 8.0, 'Max Drift', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 420, y, 8.0, 'Critical Member', bold: true, r: 1, g: 1, bl: 1);
      _text(b, 510, y, 8.0, 'NG Cnt', bold: true, r: 1, g: 1, bl: 1);
      y -= 16;

      for (final e in envelopeResult.entries) {
        final isGov = e.shortCode == envelopeResult.governingCombo.shortCode;
        if (isGov) {
          b.writeln('0.99 0.95 0.86 rg 36 ${y - 4} 523 15 re f');
        }
        _text(b, 42, y, 8.0, '${e.shortCode}${isGov ? " [GOV]" : ""}', bold: isGov, r: 0.1, g: 0.15, bl: 0.25);
        _text(b, 130, y, 8.0, '${e.maxCodeRatio.toStringAsFixed(3)} (${(e.maxCodeRatio * 100).toStringAsFixed(0)}%)', bold: isGov, r: e.maxCodeRatio > 1 ? 0.85 : 0.1, g: e.maxCodeRatio > 1 ? 0.15 : 0.2, bl: 0.2);
        _text(b, 230, y, 8.0, '${e.maxDeflectionMm.toStringAsFixed(2)} mm', r: 0.12, g: 0.18, bl: 0.26);
        _text(b, 330, y, 8.0, '1/${(1.0 / math.max(1e-5, e.maxDriftRatio)).toStringAsFixed(0)}', r: 0.12, g: 0.18, bl: 0.26);
        _text(b, 420, y, 8.0, e.criticalMemberId, r: 0.12, g: 0.18, bl: 0.26);
        _text(b, 515, y, 8.0, '${e.overstressedCount}', r: e.overstressedCount > 0 ? 0.85 : 0.1, g: 0.2, bl: 0.2);
        y -= 16;
      }
    }

    // 3. Modal Eigenvalue, Floor Vibration & Moving Path Summary
    y -= 14;
    _sectionHeader(b, 36, y, '7. MODAL EIGENVALUE, FLOOR VIBRATION (AISC DG11) & MOVING PATH');
    y -= 18;
    if (modalResult != null) {
      final modeStr = modalResult.buildingModes
          .map((m) => 'Mode ${m.modeNumber}: ${m.frequencyHz.toStringAsFixed(2)} Hz (T=${m.periodSec.toStringAsFixed(2)}s)')
          .join('   |   ');
      _text(b, 42, y, 8.3, 'Building Natural Modes (${modalResult.solverBackend}): $modeStr', r: 0.12, g: 0.18, bl: 0.28);
      y -= 15;
      _text(
        b,
        42,
        y,
        8.3,
        'Floor Vertical f_n = ${modalResult.floorNaturalFreqHz.toStringAsFixed(2)} Hz  |  Walking Peak Accel = ${modalResult.walkingPeakAccelPercentG.toStringAsFixed(3)}%g (Limit ${modalResult.allowableAccelPercentG.toStringAsFixed(2)}%g)  |  Comfort: ${modalResult.passesComfortCriterion ? "PASS" : "CHECK"}',
        r: 0.12,
        g: 0.18,
        bl: 0.28,
      );
      y -= 15;
      _text(
        b,
        42,
        y,
        8.3,
        'Equipment RPM Check: ${modalResult.equipmentOperatingRpm.toStringAsFixed(0)} RPM (${modalResult.equipmentFreqHz.toStringAsFixed(1)} Hz)  |  Resonance Risk: ${modalResult.isResonanceRisk ? "WARNING (ISOLATOR NEEDED)" : "NONE"}',
        bold: modalResult.isResonanceRisk,
        r: modalResult.isResonanceRisk ? 0.85 : 0.08,
        g: modalResult.isResonanceRisk ? 0.15 : 0.50,
        bl: modalResult.isResonanceRisk ? 0.15 : 0.30,
      );
      y -= 18;
    }

    if (movingPathResult != null) {
      _text(
        b,
        42,
        y,
        8.4,
        'Moving Load Path (${movingPathResult.floor}F, ${movingPathResult.totalPathLengthM.toStringAsFixed(1)} m): Peak ${movingPathResult.criticalStep.thresholdPercent.toStringAsFixed(1)}% at d=${movingPathResult.criticalStep.distanceFromStartM.toStringAsFixed(1)}m  |  Route Verdict: ${movingPathResult.isEntirePathSafe ? "SAFE TO MOVE" : "RESTRICTED / SHORING REQUIRED"}',
        bold: true,
        r: movingPathResult.isEntirePathSafe ? 0.06 : 0.85,
        g: movingPathResult.isEntirePathSafe ? 0.55 : 0.15,
        bl: movingPathResult.isEntirePathSafe ? 0.35 : 0.15,
      );
    }

    return b.toString();
  }

  static void _sectionHeader(StringBuffer b, double x, double y, String title) {
    b.writeln('0.18 0.30 0.48 rg $x ${y - 4} 523 1.2 re f');
    _text(b, x, y + 2, 9.8, title, bold: true, r: 0.10, g: 0.20, bl: 0.38);
  }

  static void _text(
    StringBuffer b,
    double x,
    double y,
    double size,
    String text, {
    bool bold = false,
    double r = 0.0,
    double g = 0.0,
    double bl = 0.0,
  }) {
    final font = bold ? '/F2' : '/F1';
    final escaped = _escapePdfText(_asciiSafe(text));
    b.writeln(
      'BT $font ${size.toStringAsFixed(1)} Tf ${r.toStringAsFixed(2)} ${g.toStringAsFixed(2)} ${bl.toStringAsFixed(2)} rg ${x.toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td ($escaped) Tj ET',
    );
  }

  static (String, String, String) _heatRgb(double t) {
    if (t < 0.35) {
      final k = t / 0.35;
      return (
        (0.08 + 0.05 * k).toStringAsFixed(2),
        (0.32 + 0.40 * k).toStringAsFixed(2),
        (0.68 - 0.18 * k).toStringAsFixed(2),
      );
    } else if (t < 0.70) {
      final k = (t - 0.35) / 0.35;
      return (
        (0.13 + 0.78 * k).toStringAsFixed(2),
        (0.72 + 0.06 * k).toStringAsFixed(2),
        (0.50 - 0.38 * k).toStringAsFixed(2),
      );
    } else {
      final k = (t - 0.70) / 0.30;
      return (
        (0.91 + 0.06 * k).toStringAsFixed(2),
        (0.78 - 0.62 * k).toStringAsFixed(2),
        (0.12 + 0.06 * k).toStringAsFixed(2),
      );
    }
  }

  static String _asciiSafe(String raw) {
    final buf = StringBuffer();
    for (final rune in raw.runes) {
      if (rune >= 32 && rune <= 126) {
        buf.writeCharCode(rune);
      } else if (rune == 0x00D7) {
        buf.write('x');
      } else if (rune == 0x00B2) {
        buf.write('2');
      } else if (rune == 0x00B7) {
        buf.write(' ');
      }
    }
    final cleaned = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? 'BIM Model' : cleaned;
  }

  static String _escapePdfText(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('(', '\\(')
      .replaceAll(')', '\\)');

  static Uint8List _assemblePdfDocument(List<String> pageStreams) {
    final out = BytesBuilder();
    final offsets = <int>[0]; // object 0 unused

    void writeAscii(String s) => out.add(latin1.encode(s));
    void addObject(int id, String body) {
      while (offsets.length <= id) {
        offsets.add(0);
      }
      offsets[id] = out.length;
      writeAscii('$id 0 obj\n$body\nendobj\n');
    }

    writeAscii('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

    // Obj 1: Catalog, Obj 2: Pages, Obj 3: Font Helvetica, Obj 4: Font Helvetica-Bold
    final pageIds = <int>[];
    int nextId = 5;
    for (int i = 0; i < pageStreams.length; i++) {
      pageIds.add(nextId);
      nextId += 2; // page obj + content stream obj
    }

    addObject(1, '<< /Type /Catalog /Pages 2 0 R >>');
    addObject(
      2,
      '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pageIds.length} >>',
    );
    addObject(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
    addObject(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>');

    for (int i = 0; i < pageStreams.length; i++) {
      final pageObjId = pageIds[i];
      final contentObjId = pageObjId + 1;
      final streamBytes = latin1.encode(pageStreams[i]);

      addObject(
        pageObjId,
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> '
        '/Contents $contentObjId 0 R >>',
      );
      while (offsets.length <= contentObjId) {
        offsets.add(0);
      }
      offsets[contentObjId] = out.length;
      writeAscii('$contentObjId 0 obj\n<< /Length ${streamBytes.length} >>\nstream\n');
      out.add(streamBytes);
      writeAscii('\nendstream\nendobj\n');
    }

    final xrefPos = out.length;
    writeAscii('xref\n0 ${offsets.length}\n');
    writeAscii('0000000000 65535 f \n');
    for (int i = 1; i < offsets.length; i++) {
      writeAscii('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    writeAscii(
      'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xrefPos\n%%EOF\n',
    );
    return out.toBytes();
  }
}
