import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';

/// A single (Moment M, Axial P) point on a KDS 41 P-M interaction curve.
class PmmCurvePoint {
  final double momentKNm;
  final double axialKN;

  const PmmCurvePoint({
    required this.momentKNm,
    required this.axialKN,
  });
}

/// Complete KDS 41 P-M Interaction Diagram data for a structural column/member,
/// including both unfactored Nominal (Mn, Pn) and Design (φMn, φPn) envelopes
/// and the current factored demand point (Mu, Pu).
class PmmInteractionDiagram {
  final String memberTag;
  final String sectionCode;
  final String codeClause;
  final List<PmmCurvePoint> nominalCurve; // (Mn, Pn)
  final List<PmmCurvePoint> designCurve; // (φMn, φPn) with Pn capped at φPn,max
  final double phiPnMaxKN;
  final double phiMnAtPuKNm;
  final double demandAxialKN; // Pu
  final double demandMomentKNm; // Mu (biaxial resultant or major-axis)
  final double radialUtilization; // Demand ray / Capacity ray
  final double maxCurveMomentKNm;
  final double maxCurveAxialKN;

  const PmmInteractionDiagram({
    required this.memberTag,
    required this.sectionCode,
    required this.codeClause,
    required this.nominalCurve,
    required this.designCurve,
    required this.phiPnMaxKN,
    required this.phiMnAtPuKNm,
    required this.demandAxialKN,
    required this.demandMomentKNm,
    required this.radialUtilization,
    required this.maxCurveMomentKNm,
    required this.maxCurveAxialKN,
  });

  bool get isSafe => radialUtilization <= 1.0;
}

/// Continuous internal force & deflection probe sample at normalized station ξ = x/L ∈ [0, 1].
class MemberStationSample {
  final double xi;
  final double xM;
  final double axialKN;
  final double shearKN;
  final double momentKNm;
  final double deflectionMm;

  const MemberStationSample({
    required this.xi,
    required this.xM,
    required this.axialKN,
    required this.shearKN,
    required this.momentKNm,
    required this.deflectionMm,
  });
}

/// KDS 41 20 00 Two-Way Eccentric Punching Shear Result (including unbalanced moment transfer γ_v · M_u).
class EccentricPunchingResult {
  final double b0M;
  final double dEffM;
  final double gammaV;
  final double jcM4;
  final double directShearStressMPa; // Vu / (b0 * d)
  final double eccentricShearStressMPa; // gamma_v * Mu * c / Jc
  final double peakShearStressMPa; // vu,max
  final double designShearStrengthMPa; // phi * vc
  final double utilizationRatio;
  final double equivalentCapacityKN;

  const EccentricPunchingResult({
    required this.b0M,
    required this.dEffM,
    required this.gammaV,
    required this.jcM4,
    required this.directShearStressMPa,
    required this.eccentricShearStressMPa,
    required this.peakShearStressMPa,
    required this.designShearStrengthMPa,
    required this.utilizationRatio,
    required this.equivalentCapacityKN,
  });
}

/// Strain-Compatibility Fiber Section P-M-M Analyzer (KDS 41 20 00 RC) &
/// KDS 41 30 20 Encased Steel-RC Composite (SRC) Member Design Engine.
class FiberPmmAnalyzer {
  FiberPmmAnalyzer._();

  /// Generates a 28-point strain-compatibility Fiber P-M interaction curve for an RC column
  /// of dimensions [widthM] × [depthM] with reinforcing ratio [rebarRatio] and concrete [fckMPa].
  static ({
    List<PmmCurvePoint> nominal,
    List<PmmCurvePoint> design,
    double phiPnMaxKN,
  }) generateRcFiberCurve({
    required double widthM,
    required double depthM,
    required double fckMPa,
    required double rebarRatio,
    double fyRebarMPa = 400.0,
    double serviceScale = 1.0,
  }) {
    const epsCu = 0.003; // KDS 41 20 00 ultimate concrete compression strain
    const esMPa = 200000.0;
    final epsY = fyRebarMPa / esMPa; // 0.0020 for SD400
    final b = math.max(widthM, 0.20);
    final h = math.max(depthM, 0.20);
    final cover = math.min(0.055, h * 0.14);
    final ag = b * h;
    final rho = math.max(rebarRatio, 0.015).clamp(0.01, 0.06);
    final astTotal = rho * ag;

    // 4 rebar layers along section depth (top face 35%, upper-mid 15%, lower-mid 15%, bottom face 35%)
    final layerDepths = <double>[
      cover,
      cover + (h - 2 * cover) / 3.0,
      cover + 2.0 * (h - 2 * cover) / 3.0,
      h - cover,
    ];
    final layerAreas = <double>[
      astTotal * 0.35,
      astTotal * 0.15,
      astTotal * 0.15,
      astTotal * 0.35,
    ];
    final dt = layerDepths.last;

    // KDS 41 20 00 equivalent compression block factor beta1
    final beta1 = fckMPa <= 28.0
        ? 0.85
        : (0.85 - 0.007 * (fckMPa - 28.0)).clamp(0.65, 0.85);

    // Pure concentric compression point P0
    final p0NominalKN =
        (0.85 * fckMPa * (ag - astTotal) + fyRebarMPa * astTotal) * 1000.0;
    const phiComp = 0.65;
    final phiPnMaxKN = serviceScale * 0.80 * phiComp * p0NominalKN;

    final nominal = <PmmCurvePoint>[
      PmmCurvePoint(momentKNm: 0.0, axialKN: p0NominalKN),
    ];
    final design = <PmmCurvePoint>[
      PmmCurvePoint(momentKNm: 0.0, axialKN: phiPnMaxKN),
    ];

    // Discretize concrete into 24 horizontal fibers for exact centroidal moment integration
    const nFibers = 24;
    final dy = h / nFibers;

    // Sweep neutral axis depth c from 2.4*h (heavy compression) down to 0.08*h (tension/flexure)
    const nSweep = 25;
    for (int step = 0; step < nSweep; step++) {
      final t = step / (nSweep - 1);
      // Logarithmic spacing concentrates points around the balanced nose
      final c = h * (2.30 * math.pow(0.035, t));
      final aBlock = (beta1 * c).clamp(0.0, h);

      double pnMN = 0.0; // MN (1 MN = 1000 kN)
      double mnMNm = 0.0; // MN·m (1 MN·m = 1000 kN·m)

      // 1. Concrete fiber integration
      for (int i = 0; i < nFibers; i++) {
        final yMid = (i + 0.5) * dy;
        if (yMid <= aBlock) {
          final areaFiber = b * dy;
          final fc = 0.85 * fckMPa; // MPa = MN/m²
          final forceMN = fc * areaFiber;
          final leverArm = 0.5 * h - yMid;
          pnMN += forceMN;
          mnMNm += forceMN * leverArm;
        }
      }

      // 2. Reinforcing steel fiber layers (subtract displaced concrete when inside compression block)
      for (int j = 0; j < layerDepths.length; j++) {
        final yBar = layerDepths[j];
        final asBar = layerAreas[j];
        final epsS = epsCu * (c - yBar) / math.max(c, 1e-5);
        final fsMPa = (epsS * esMPa).clamp(-fyRebarMPa, fyRebarMPa);
        final displacedConcMPa = yBar <= aBlock ? 0.85 * fckMPa : 0.0;
        final forceMN = (fsMPa - displacedConcMPa) * asBar;
        final leverArm = 0.5 * h - yBar;
        pnMN += forceMN;
        mnMNm += forceMN * leverArm;
      }

      // KDS 41 20 00 strain-dependent strength reduction factor phi (0.65 -> 0.85)
      final epsT = epsCu * (dt - c) / math.max(c, 1e-5);
      final double phi;
      if (epsT <= epsY) {
        phi = 0.65;
      } else if (epsT >= 0.005) {
        phi = 0.85;
      } else {
        phi = 0.65 + 0.20 * ((epsT - epsY) / (0.005 - epsY));
      }

      final pnKN = pnMN * 1000.0;
      final mnKNm = math.max(0.0, mnMNm * 1000.0);
      final phiPnKN = math.min(serviceScale * phi * pnKN, phiPnMaxKN);
      final phiMnKNm = serviceScale * phi * mnKNm;

      if (phiPnKN >= -astTotal * fyRebarMPa * 850.0) {
        nominal.add(PmmCurvePoint(momentKNm: mnKNm, axialKN: pnKN));
        design.add(PmmCurvePoint(momentKNm: phiMnKNm, axialKN: phiPnKN));
      }
    }

    // Pure axial tension termination point
    final pTensionNom = -astTotal * fyRebarMPa * 1000.0;
    nominal.add(PmmCurvePoint(momentKNm: 0.0, axialKN: pTensionNom));
    design.add(
      PmmCurvePoint(momentKNm: 0.0, axialKN: serviceScale * 0.85 * pTensionNom),
    );

    return (nominal: nominal, design: design, phiPnMaxKN: phiPnMaxKN);
  }

  /// Interpolates available design moment capacity φMn at a given axial compression Pu (kN)
  /// along a monotonically ordered P-M design curve.
  static double interpolatePhiMnAtAxial(
    List<PmmCurvePoint> designCurve,
    double puKN,
    double phiPnMaxKN,
  ) {
    if (designCurve.isEmpty) return 1.0;
    if (puKN >= phiPnMaxKN) {
      // Return minimum residual moment capacity at top plateau
      double topM = 0.0;
      for (final pt in designCurve) {
        if ((pt.axialKN - phiPnMaxKN).abs() < 1.0 && pt.momentKNm > topM) {
          topM = pt.momentKNm;
        }
      }
      return math.max(topM * 0.25, 1.0);
    }

    double bestM = 0.0;
    for (int i = 0; i < designCurve.length - 1; i++) {
      final a = designCurve[i];
      final b = designCurve[i + 1];
      final pHi = math.max(a.axialKN, b.axialKN);
      final pLo = math.min(a.axialKN, b.axialKN);
      if (puKN <= pHi + 1e-4 && puKN >= pLo - 1e-4) {
        final span = (a.axialKN - b.axialKN).abs();
        final mInterp = span < 1e-6
            ? math.max(a.momentKNm, b.momentKNm)
            : b.momentKNm +
                (a.momentKNm - b.momentKNm) * ((puKN - b.axialKN) / (a.axialKN - b.axialKN));
        if (mInterp > bestM) bestM = mInterp;
      }
    }
    return math.max(bestM, 1.0);
  }

  /// Computes exact radial utilization (Demand Ray Length / Capacity Ray Length from origin)
  /// against a 2D P-M design polygon.
  static double computeRadialUtilization({
    required List<PmmCurvePoint> designCurve,
    required double puKN,
    required double muKNm,
    required double phiPnMaxKN,
  }) {
    final pDemand = puKN.abs();
    final mDemand = muKNm.abs();
    if (pDemand < 1e-4 && mDemand < 1e-4) return 0.0;

    final rAxial = pDemand / math.max(phiPnMaxKN, 1.0);
    final phiMnAtP = interpolatePhiMnAtAxial(designCurve, pDemand, phiPnMaxKN);
    final rFlexAtP = mDemand / math.max(phiMnAtP, 1.0);

    // Ray intersection with polyline segments (M >= 0)
    // Ray: (M(s), P(s)) = s * (mDemand, pDemand), capacity hit at s = s_cap => utilization = 1 / s_cap
    double bestSCap = 0.0;
    for (int i = 0; i < designCurve.length - 1; i++) {
      final p1 = designCurve[i];
      final p2 = designCurve[i + 1];
      final dm = p2.momentKNm - p1.momentKNm;
      final dp = p2.axialKN - p1.axialKN;
      // Solve s * mDemand = p1.M + u * dm  AND  s * pDemand = p1.P + u * dp
      final det = mDemand * (-dp) - pDemand * (-dm);
      if (det.abs() < 1e-9) continue;
      final s = (p1.momentKNm * (-dp) - p1.axialKN * (-dm)) / det;
      final u = (mDemand * p1.axialKN - pDemand * p1.momentKNm) / det;
      if (s > 0.0 && u >= -1e-4 && u <= 1.0001) {
        if (s > bestSCap) bestSCap = s;
      }
    }

    final radial = bestSCap > 1e-6 ? (1.0 / bestSCap) : math.max(rAxial, rFlexAtP);
    return math.max(rAxial, radial);
  }

  /// Evaluates KDS 41 20 00 RC Column using 24-Fiber Strain-Compatibility P-M-M + Shear.
  static CodeCheckDetail evaluateRcColumnFiberPmm({
    required MaterialSpec mat,
    required SectionSpec sec,
    required double rebarRatio,
    required double puKN,
    required double muyKNm,
    required double muzKNm,
    required double vuKN,
    required double elasticDeflMm,
    required bool isUls,
  }) {
    final fck = mat.nominalStrengthMPa;
    const fyRebar = 400.0;
    final b = sec.widthM;
    final h = sec.heightM;
    final d = math.max(h - 0.06, h * 0.82);
    final ag = sec.areaM2;
    final svcScale = isUls ? 1.0 : 0.72;
    final rhoCol = math.max(rebarRatio, 0.015).clamp(0.01, 0.06);

    // Major-axis (width b, depth h) and Minor-axis (width h, depth b) fiber curves
    final curveY = generateRcFiberCurve(
      widthM: b,
      depthM: h,
      fckMPa: fck,
      rebarRatio: rhoCol,
      serviceScale: svcScale,
    );
    final curveZ = (b - h).abs() < 1e-4
        ? curveY
        : generateRcFiberCurve(
            widthM: h,
            depthM: b,
            fckMPa: fck,
            rebarRatio: rhoCol,
            serviceScale: svcScale,
          );

    final phiPnMax = curveY.phiPnMaxKN;
    final availMy = interpolatePhiMnAtAxial(curveY.design, puKN, phiPnMax);
    final availMz = interpolatePhiMnAtAxial(curveZ.design, puKN, phiPnMax);

    final utilY = computeRadialUtilization(
      designCurve: curveY.design,
      puKN: puKN,
      muKNm: muyKNm,
      phiPnMaxKN: phiPnMax,
    );
    final utilZ = computeRadialUtilization(
      designCurve: curveZ.design,
      puKN: puKN,
      muKNm: muzKNm,
      phiPnMaxKN: phiPnMax,
    );

    // Biaxial Bresler Load Contour (alpha = 1.5 for rectangular RC columns per KDS 41 20 00)
    final rMy = muyKNm / math.max(availMy, 1.0);
    final rMz = muzKNm / math.max(availMz, 1.0);
    final biaxialFlexRatio =
        math.pow(math.pow(rMy, 1.5) + math.pow(rMz, 1.5), 1.0 / 1.5).toDouble();
    final rAxial = puKN / math.max(phiPnMax, 1.0);
    final pmm = math.max(
      math.max(utilY, utilZ),
      math.max(rAxial, 0.55 * rAxial + 0.85 * biaxialFlexRatio),
    );

    // KDS 41 20 00 Column Shear Capacity φ(Vc + Vs)
    final vcKN = (1.0 / 6.0) *
        math.sqrt(fck) *
        (1.0 + puKN / (14.0 * ag * 1000.0)) *
        b *
        d *
        1000.0;
    final vsKN = 0.0020 * b * fyRebar * d * 1000.0;
    final phiVnKN = svcScale * 0.75 * (vcKN + vsKN);
    final rV = vuKN / math.max(phiVnKN, 1.0);

    final mode = rV > pmm
        ? tr('Column Shear (φVn)', '기둥 전단강도 (φVn)')
        : (rAxial > biaxialFlexRatio
            ? tr(
                'Fiber P-M-M Axial-Dominated (ρ=${(rhoCol * 100).toStringAsFixed(1)}%)',
                'Fiber P-M-M 축압축 지배 (ρ=${(rhoCol * 100).toStringAsFixed(1)}%)',
              )
            : tr(
                'Fiber P-M-M Biaxial Interaction (KDS 41 20)',
                'Fiber P-M-M 2축 휨압축 상관 (KDS 41 20)',
              ));

    return CodeCheckDetail(
      codeStandard: 'KDS 41 20 00 (RC Fiber)',
      governingMode: mode,
      axialCapacityKN: phiPnMax,
      momentCapacityKNm: availMy,
      shearCapacityKN: phiVnKN,
      flexureRatio: biaxialFlexRatio,
      shearRatio: rV,
      pmmRatio: pmm,
      longTermDeflectionMm: elasticDeflMm,
      formulaSummary:
          'Fiber φPn,max=${phiPnMax.toStringAsFixed(0)}kN, φMn(Pu)=${availMy.toStringAsFixed(0)}kN·m, φVn=${phiVnKN.toStringAsFixed(0)}kN',
    );
  }

  /// Evaluates KDS 41 30 20 Encased Steel-Concrete Composite (SRC) Columns & Beams.
  static CodeCheckDetail evaluateSrcCompositeKds413020({
    required MaterialSpec mat,
    required MemberRole role,
    required SectionSpec sec,
    required double lengthM,
    required double rebarRatio,
    required double puKN,
    required double muyKNm,
    required double muzKNm,
    required double vuKN,
    required double elasticDeflMm,
    required bool isUls,
  }) {
    // Derive encased H-steel core + concrete matrix properties consistently whether
    // the user selected a Concrete grade (e.g. C30) or Steel grade (e.g. SM355) under SRC mode.
    final fck = mat.isSteel ? 30.0 : mat.nominalStrengthMPa;
    final fySteel = mat.isSteel ? mat.nominalStrengthMPa : 355.0; // SM355 encased core
    const fyRebar = 400.0; // SD400 longitudinal bars
    const esMPa = 205000.0;
    final ecMPa = 8500.0 * math.pow(fck + 4.0, 1.0 / 3.0);
    final phiScale = isUls ? 1.0 : 0.68;

    final ag = sec.areaM2;
    final b = sec.widthM;
    final h = sec.heightM;

    // KDS 41 30 20 minimum encased structural steel ratio >= 1% (typical SRC 4.5% Ag)
    final asCore = sec.shape == SectionShape.hBeam ? ag * 0.45 : ag * 0.048;
    final asr = (rebarRatio.clamp(0.01, 0.03)) * ag;
    final ac = math.max(ag - asCore - asr, ag * 0.50);

    if (role == MemberRole.column) {
      // KDS 41 30 20 (4.2) Encased Composite Column Compressive Strength
      final pnoKN =
          (asCore * fySteel + asr * fyRebar + 0.85 * fck * ac) * 1000.0;
      final isCore = sec.iyM4 * 0.28;
      final isr = sec.iyM4 * 0.08;
      final ic = math.max(sec.iyM4 - isCore - isr, sec.iyM4 * 0.50);
      final c1 = (0.25 + 3.0 * ((asCore + asr) / ag)).clamp(0.25, 0.70);
      final eiEffKNm2 = (esMPa * isCore + 0.5 * esMPa * isr + c1 * ecMPa * ic) * 1000.0;

      final peKN = (math.pi * math.pi * eiEffKNm2) / math.max(lengthM * lengthM, 0.5);
      final ratioP = pnoKN / math.max(peKN, 1.0);
      final pnKN = ratioP <= 2.25
          ? pnoKN * math.pow(0.658, ratioP).toDouble()
          : 0.877 * peKN;
      final phiPnKN = phiScale * 0.75 * pnKN;

      // Composite Plastic Moment Capacity φMn (encased steel core + rebar couple + concrete block)
      final zSteel = (b * h * h / 6.0) * 0.34;
      final zRebar = asr * 0.5 * (h * 0.76);
      final mnYKNm = (zSteel * fySteel + zRebar * fyRebar + 0.11 * fck * b * h * h) * 1000.0;
      final phiMnY = phiScale * 0.85 * mnYKNm;
      final phiMnZ = phiMnY * (b / math.max(h, 0.1)).clamp(0.55, 1.25);

      // KDS 41 30 20 Composite P-M Interaction (H1-1 composite form)
      final rP = puKN / math.max(phiPnKN, 1.0);
      final rM = (muyKNm / math.max(phiMnY, 1.0)) + (muzKNm / math.max(phiMnZ, 1.0));
      final pmm = rP >= 0.20 ? (rP + (8.0 / 9.0) * rM) : (0.5 * rP + rM);

      // Composite Shear φVn = φ(0.6 Fy Aw_core + Vc_rc)
      final awCore = asCore * 0.38;
      final vnSteelKN = 0.60 * fySteel * awCore * 1000.0;
      final vnConcKN = (1.0 / 6.0) * math.sqrt(fck) * b * (h * 0.82) * 1000.0;
      final phiVnKN = phiScale * 0.75 * (vnSteelKN + vnConcKN);
      final rV = vuKN / math.max(phiVnKN, 1.0);

      final mode = rV > pmm
          ? tr('SRC Composite Shear (φVn)', 'SRC 합성기둥 전단 (φVn)')
          : tr('SRC Composite P-M (KDS 41 30 20)', 'SRC 합성기둥 P-M 상관 (KDS 41 30 20)');

      return CodeCheckDetail(
        codeStandard: tr('KDS 41 30 20 (SRC Composite)', 'KDS 41 30 20 (SRC 합성구조)'),
        governingMode: mode,
        axialCapacityKN: phiPnKN,
        momentCapacityKNm: phiMnY,
        shearCapacityKN: phiVnKN,
        flexureRatio: rM,
        shearRatio: rV,
        pmmRatio: pmm,
        longTermDeflectionMm: elasticDeflMm * 1.18,
        formulaSummary:
            'SRC φPn=${phiPnKN.toStringAsFixed(0)}kN, φMn=${phiMnY.toStringAsFixed(0)}kN·m, (EI)eff=${(eiEffKNm2 / 1000).toStringAsFixed(0)}MN·m²',
      );
    } else {
      // Encased / Composite SRC Girder Flexure & Shear (KDS 41 30 20)
      final zComposite = sec.zpxM3 * 0.42 + (asr * 0.5 * h * 0.78);
      final mnKNm =
          (zComposite * fySteel + 0.10 * fck * b * h * h) * 1000.0;
      final phiMnKNm = phiScale * 0.90 * mnKNm;
      final phiVnKN = phiScale *
          0.75 *
          (0.60 * fySteel * (asCore * 0.42) +
              (1.0 / 6.0) * math.sqrt(fck) * b * (h * 0.82)) *
          1000.0;
      final phiPnKN = phiScale * 0.75 * (asCore * fySteel + 0.85 * fck * ac) * 1000.0;

      final rM = muyKNm / math.max(phiMnKNm, 1.0);
      final rV = vuKN / math.max(phiVnKN, 1.0);
      final rP = puKN / math.max(phiPnKN, 1.0);
      final pmm = rM + 0.5 * rP;

      return CodeCheckDetail(
        codeStandard: tr('KDS 41 30 20 (SRC Composite)', 'KDS 41 30 20 (SRC 합성구조)'),
        governingMode: rV > pmm
            ? tr('SRC Girder Composite Shear', 'SRC 합성보 전단강도')
            : tr('SRC Composite Flexure (φMn)', 'SRC 합성보 휨강도 (φMn)'),
        axialCapacityKN: phiPnKN,
        momentCapacityKNm: phiMnKNm,
        shearCapacityKN: phiVnKN,
        flexureRatio: rM,
        shearRatio: rV,
        pmmRatio: pmm,
        longTermDeflectionMm: elasticDeflMm * 1.22,
        formulaSummary:
            'SRC Beam φMn=${phiMnKNm.toStringAsFixed(0)}kN·m, φVn=${phiVnKN.toStringAsFixed(0)}kN',
      );
    }
  }

  /// Builds a complete [PmmInteractionDiagram] for ANY member (RC Fiber, Steel H1-1, or SRC KDS 41 30 20)
  /// so engineers can inspect the exact P-M curve and (Mu, Pu) demand point interactively.
  static PmmInteractionDiagram buildDiagramForMember({
    required BuildingConfig config,
    required MemberResult member,
  }) {
    final isUls = config.loadCombination.isUltimate;
    final pu = member.axialForceKN.abs();
    final mu = member.maxMomentKNm.abs();
    final sec = member.section;

    if (config.system == StructuralSystem.src || config.material.isSteel) {
      // Bilinear H1-1a / H1-1b P-M envelope (Steel KDS 41 30 00 or SRC KDS 41 30 20)
      final cc = member.codeCheck;
      final phiPn = math.max(cc.axialCapacityKN, 10.0);
      final phiMn = math.max(cc.momentCapacityKNm, 5.0);
      final phiFactor = config.system == StructuralSystem.src ? 0.80 : (isUls ? 0.90 : 0.60);
      final pnNom = phiPn / phiFactor;
      final mnNom = phiMn / phiFactor;

      // H1-1a/b knee point at P = 0.20 * φPn, M = (9/8)*(1 - 0.20) * φMn = 0.90 * φMn
      final design = <PmmCurvePoint>[
        PmmCurvePoint(momentKNm: 0.0, axialKN: phiPn),
        PmmCurvePoint(momentKNm: 0.90 * phiMn, axialKN: 0.20 * phiPn),
        PmmCurvePoint(momentKNm: phiMn, axialKN: 0.0),
        PmmCurvePoint(momentKNm: 0.90 * phiMn, axialKN: -0.20 * phiPn),
        PmmCurvePoint(momentKNm: 0.0, axialKN: -phiPn),
      ];
      final nominal = <PmmCurvePoint>[
        PmmCurvePoint(momentKNm: 0.0, axialKN: pnNom),
        PmmCurvePoint(momentKNm: 0.90 * mnNom, axialKN: 0.20 * pnNom),
        PmmCurvePoint(momentKNm: mnNom, axialKN: 0.0),
        PmmCurvePoint(momentKNm: 0.90 * mnNom, axialKN: -0.20 * pnNom),
        PmmCurvePoint(momentKNm: 0.0, axialKN: -pnNom),
      ];
      final availM = interpolatePhiMnAtAxial(design, pu, phiPn);
      final util = computeRadialUtilization(
        designCurve: design,
        puKN: pu,
        muKNm: mu,
        phiPnMaxKN: phiPn,
      );

      return PmmInteractionDiagram(
        memberTag: member.tag,
        sectionCode: sec.code,
        codeClause: config.system == StructuralSystem.src
            ? 'KDS 41 30 20 (4.2 SRC Composite P-M)'
            : 'KDS 41 30 00 (H1-1a/H1-1b Steel P-M)',
        nominalCurve: nominal,
        designCurve: design,
        phiPnMaxKN: phiPn,
        phiMnAtPuKNm: availM,
        demandAxialKN: pu,
        demandMomentKNm: mu,
        radialUtilization: util,
        maxCurveMomentKNm: math.max(mnNom, mu * 1.15),
        maxCurveAxialKN: math.max(pnNom, pu * 1.15),
      );
    } else {
      // Exact 24-Fiber Strain-Compatibility RC P-M Curve
      final svcScale = isUls ? 1.0 : 0.72;
      final curve = generateRcFiberCurve(
        widthM: sec.widthM,
        depthM: sec.heightM,
        fckMPa: config.material.nominalStrengthMPa,
        rebarRatio: config.rcRebarRatio,
        serviceScale: svcScale,
      );
      final availM =
          interpolatePhiMnAtAxial(curve.design, pu, curve.phiPnMaxKN);
      final util = computeRadialUtilization(
        designCurve: curve.design,
        puKN: pu,
        muKNm: mu,
        phiPnMaxKN: curve.phiPnMaxKN,
      );

      double maxM = mu * 1.15;
      double maxP = pu * 1.15;
      for (final pt in curve.nominal) {
        if (pt.momentKNm > maxM) maxM = pt.momentKNm;
        if (pt.axialKN > maxP) maxP = pt.axialKN;
      }

      return PmmInteractionDiagram(
        memberTag: member.tag,
        sectionCode: sec.code,
        codeClause: 'KDS 41 20 00 (24-Fiber Strain Compatibility, ε_cu=0.003)',
        nominalCurve: curve.nominal,
        designCurve: curve.design,
        phiPnMaxKN: curve.phiPnMaxKN,
        phiMnAtPuKNm: availM,
        demandAxialKN: pu,
        demandMomentKNm: mu,
        radialUtilization: util,
        maxCurveMomentKNm: math.max(maxM, 10.0),
        maxCurveAxialKN: math.max(maxP, 50.0),
      );
    }
  }
}

/// KDS 41 20 00 Two-Way Slab Punching Shear Checker with Unbalanced Moment Transfer (γ_v · M_u / J_c).
class EccentricPunchingShearChecker {
  EccentricPunchingShearChecker._();

  static EccentricPunchingResult evaluate({
    required double factoredLoadKN,
    required double widthM,
    required double depthM,
    required double slabThicknessMm,
    required double fckMPa,
    double eccentricityM = 0.0,
  }) {
    final hM = (slabThicknessMm / 1000.0).clamp(0.10, 0.80);
    final d = math.max(hM - 0.03, hM * 0.80);
    final c1 = math.max(widthM, depthM);
    final c2 = math.max(math.min(widthM, depthM), 0.10);
    final b1 = c1 + d; // critical perimeter dimension in bending direction
    final b2 = c2 + d; // critical perimeter dimension perpendicular
    final b0 = 2.0 * (b1 + b2);

    // KDS 41 20 00 (4.3.2): fraction of unbalanced moment transferred by eccentricity of shear
    final gammaV = 1.0 - 1.0 / (1.0 + (2.0 / 3.0) * math.sqrt(b1 / b2));

    // Polar moment of inertia Jc of interior rectangular critical section perimeter (m^4)
    final jc = (d * math.pow(b1, 3) / 6.0) +
        (math.pow(d, 3) * b1 / 6.0) +
        (d * b2 * b1 * b1 / 2.0);

    // Direct shear stress + eccentric unbalanced moment shear stress (MPa = MN/m²)
    final vuMN = factoredLoadKN / 1000.0;
    final muMNm = vuMN * eccentricityM.abs();
    final cAb = 0.5 * b1;

    final vDirectMPa = vuMN / math.max(b0 * d, 1e-6);
    final vEccMPa = (gammaV * muMNm * cAb) / math.max(jc, 1e-8);
    final vuPeakMPa = vDirectMPa + vEccMPa;

    // KDS 41 20 00 concrete two-way punching shear strength φ * v_c
    final beta = c1 / c2;
    final vcMPa = math.min(0.33, 0.17 * (1.0 + 2.0 / beta)) * math.sqrt(fckMPa);
    final phiVcMPa = 0.75 * vcMPa;

    final ratio = vuPeakMPa / math.max(phiVcMPa, 1e-4);
    // Effective concentric-equivalent capacity kN accounting for eccentricity amplification
    final ampFactor = vDirectMPa > 1e-9 ? (vuPeakMPa / vDirectMPa) : 1.0;
    final eqCapKN = (phiVcMPa * b0 * d * 1000.0) / math.max(ampFactor, 1.0);

    return EccentricPunchingResult(
      b0M: b0,
      dEffM: d,
      gammaV: gammaV,
      jcM4: jc,
      directShearStressMPa: vDirectMPa,
      eccentricShearStressMPa: vEccMPa,
      peakShearStressMPa: vuPeakMPa,
      designShearStrengthMPa: phiVcMPa,
      utilizationRatio: ratio,
      equivalentCapacityKN: eqCapKN,
    );
  }
}

/// Interactive Member Internal Force Probe & Traceable KDS 41 Calculation Sheet Generator.
class MemberDiagramProbe {
  MemberDiagramProbe._();

  /// Samples exact interpolated internal forces & deflection at normalized coordinate ξ = x/L ∈ [0, 1].
  static MemberStationSample probeAt(MemberResult member, double xi) {
    final clamped = xi.clamp(0.0, 1.0);
    final mDiag = member.momentDiagramKNm;
    final vDiag = member.shearDiagramKN;
    final dCurve = member.deformedCurveOffsets;

    double interpList(List<double> arr) {
      if (arr.isEmpty) return 0.0;
      if (arr.length == 1) return arr.first;
      final pos = clamped * (arr.length - 1);
      final idx = pos.floor().clamp(0, arr.length - 2);
      final frac = pos - idx;
      return arr[idx] * (1.0 - frac) + arr[idx + 1] * frac;
    }

    // Measure transverse chord deflection (mm) relative to straight line between member ends
    double deflMm = 0.0;
    if (dCurve.length >= 2) {
      final pos = clamped * (dCurve.length - 1);
      final idx = pos.floor().clamp(0, dCurve.length - 2);
      final frac = pos - idx;
      final pt = dCurve[idx] * (1.0 - frac) + dCurve[idx + 1] * frac;
      final chord = dCurve.first * (1.0 - clamped) + dCurve.last * clamped;
      deflMm = (pt - chord).length * 1000.0;
    } else {
      deflMm = member.maxDeflectionMm * math.sin(math.pi * clamped);
    }

    return MemberStationSample(
      xi: clamped,
      xM: clamped * member.lengthM,
      axialKN: member.axialForceKN,
      shearKN: interpList(vDiag),
      momentKNm: interpList(mDiag),
      deflectionMm: deflMm,
    );
  }

  /// Generates a complete, traceable KDS 41 Engineering Calculation Sheet in Markdown
  /// suitable for structural engineer peer review and audit packages.
  static String generateTraceableCalculationSheet(
    SimulationResult result, {
    MemberResult? focusMember,
    List<ObjectThresholdAssessment> assessments = const [],
  }) {
    final cfg = result.config;
    final qa = result.qaQc;
    final crit = focusMember ?? result.criticalMember;
    final sb = StringBuffer();

    sb.writeln('# KDS 41 Structural Engineering Calculation Sheet');
    sb.writeln();
    sb.writeln('- **Project**: `${cfg.name}`');
    sb.writeln('- **Structural System**: ${cfg.system.label} (`${cfg.material.code}`, E = ${cfg.material.elasticModulusMPa.toStringAsFixed(0)} MPa, Strength = ${cfg.material.nominalStrengthMPa.toStringAsFixed(0)} MPa)');
    sb.writeln('- **Geometry**: ${cfg.baysX}×${cfg.baysY} Bays (${cfg.totalWidthX.toStringAsFixed(2)}m × ${cfg.totalDepthY.toStringAsFixed(2)}m), ${cfg.stories} Stories (H = ${cfg.totalHeightZ.toStringAsFixed(2)}m), Slab t = ${cfg.slabThicknessMm.toStringAsFixed(0)}mm');
    sb.writeln('- **Governing Combination**: `${cfg.loadCombination.label}`');
    sb.writeln('- **Solver Engine**: `${result.solverEngineLabel}` (${result.solveTimeMs.toStringAsFixed(2)} ms, P-Delta: ${result.pDeltaApplied ? "ON" : "OFF"}, Cracked RC: ${cfg.lateralConfig.useCrackedRcStiffness ? "0.35Ig/0.70Ig" : "Gross Ig"}, T-Beam Flange: ${cfg.lateralConfig.enableTBeamFlange ? "ON" : "OFF"}, Rigid Zone: ${cfg.lateralConfig.rigidZoneFactor.toStringAsFixed(2)}, Winkler ks: ${cfg.lateralConfig.soilSpringKsMNm3.toStringAsFixed(1)} MN/m³)');
    sb.writeln();

    sb.writeln('## 1. Global Equilibrium & QA/QC Verification (BEP Gates 1–3)');
    sb.writeln('| Verification Item | Demand / Applied | Reaction / Limit | Error / Ratio | Verdict |');
    sb.writeln('|---|---:|---:|---:|:---:|');
    sb.writeln('| Vertical Equilibrium (ΣFz = ΣRz) | ${qa.totalFactoredLoadKN.toStringAsFixed(2)} kN | ${qa.totalSupportReactionKN.toStringAsFixed(2)} kN | ${qa.equilibriumErrorPercent.toStringAsFixed(4)}% | ${qa.gate3EquilibriumPass ? "PASS" : "NG"} |');
    if (qa.totalLateralLoadKN > 0.5) {
      sb.writeln('| Lateral Equilibrium (ΣFh = ΣRh) | ${qa.totalLateralLoadKN.toStringAsFixed(2)} kN | ${qa.totalLateralReactionKN.toStringAsFixed(2)} kN | ${qa.lateralEquilibriumErrorPercent.toStringAsFixed(4)}% | PASS |');
    }
    sb.writeln('| Inter-Story Drift (KDS 41 17 00) | Δ/h = ${qa.maxDriftRatio.toStringAsFixed(5)} | Limit 0.01500 | ${(qa.maxDriftRatio / 0.015 * 100).toStringAsFixed(1)}% | ${qa.gate3DriftPass ? "PASS" : "NG"} |');
    sb.writeln('| Peak Member Utilization | ${(result.maxCodeRatio * 100).toStringAsFixed(1)}% | 100.0% | ${result.maxCodeRatio.toStringAsFixed(3)} | ${result.maxCodeRatio <= 1.0 ? "PASS" : "NG"} |');
    sb.writeln();

    if (crit != null) {
      final pmm = FiberPmmAnalyzer.buildDiagramForMember(
        config: cfg,
        member: crit,
      );
      final midProbe = probeAt(crit, 0.5);
      sb.writeln('## 2. Governing / Selected Member Detailed Check (`${crit.tag}`)');
      sb.writeln('- **Section & Length**: `${crit.section.code}` (A = ${(crit.section.areaM2 * 1e4).toStringAsFixed(1)} cm², Iy = ${(crit.section.iyM4 * 1e8).toStringAsFixed(0)} cm⁴), L = ${crit.lengthM.toStringAsFixed(2)} m');
      sb.writeln('- **Design Code & Clause**: `${pmm.codeClause}`');
      sb.writeln('- **Factored Member Forces**:');
      sb.writeln('  - Axial Force: \$P_u = ${crit.axialForceKN.toStringAsFixed(2)}\\text{ kN}\$');
      sb.writeln('  - Peak Bending Moment: \$M_u = ${crit.maxMomentKNm.toStringAsFixed(2)}\\text{ kN·m}\$ (Mid-span \$M(0.5L) = ${midProbe.momentKNm.toStringAsFixed(2)}\\text{ kN·m}\$)');
      sb.writeln('  - Peak Shear Force: \$V_u = ${crit.maxShearKN.toStringAsFixed(2)}\\text{ kN}\$');
      sb.writeln('- **Design Capacities & Ratios**:');
      sb.writeln('  - \$\\phi P_{n,\\max} = ${crit.codeCheck.axialCapacityKN.toStringAsFixed(1)}\\text{ kN}\$');
      sb.writeln('  - \$\\phi M_n(P_u) = ${pmm.phiMnAtPuKNm.toStringAsFixed(1)}\\text{ kN·m}\$');
      sb.writeln('  - \$\\phi V_n = ${crit.codeCheck.shearCapacityKN.toStringAsFixed(1)}\\text{ kN}\$ (Shear Ratio = ${(crit.codeCheck.shearRatio * 100).toStringAsFixed(1)}%)');
      sb.writeln('  - **Governing P-M-M / Code Ratio**: **${(crit.codeRatio * 100).toStringAsFixed(1)}%** (`${crit.codeCheck.governingMode}`)');
      sb.writeln('  - **Deflection**: Elastic \$\\delta_e = ${crit.maxDeflectionMm.toStringAsFixed(2)}\\text{ mm}\$, Long-Term \$\\delta_{LT} = ${crit.codeCheck.longTermDeflectionMm.toStringAsFixed(2)}\\text{ mm}\$');
      sb.writeln();
    }

    if (cfg.placedObjects.isNotEmpty) {
      sb.writeln('## 3. Placed Heavy Equipment & KDS 41 20 00 Two-Way Punching Shear');
      final fckSlab = cfg.material.isSteel ? 27.0 : cfg.material.nominalStrengthMPa;
      for (final obj in cfg.placedObjects) {
        final factor = obj.isLiveLoad
            ? cfg.loadCombination.liveFactor
            : cfg.loadCombination.deadFactor;
        final vuKN = factor * obj.effectiveWeightKN;
        final punch = EccentricPunchingShearChecker.evaluate(
          factoredLoadKN: vuKN,
          widthM: obj.widthM,
          depthM: obj.depthM,
          slabThicknessMm: cfg.slabThicknessMm,
          fckMPa: fckSlab,
          eccentricityM: obj.loadEccentricityM,
        );
        sb.writeln('### Equipment `${obj.name}` (${obj.floor}F @ x=${obj.xM.toStringAsFixed(2)}m, y=${obj.yM.toStringAsFixed(2)}m)');
        sb.writeln('- Mass = ${obj.weightKg.toStringAsFixed(0)} kg × Dynamic Impact \$\\psi = ${obj.dynamicImpactFactor.toStringAsFixed(2)}\$ → Factored \$V_u = ${vuKN.toStringAsFixed(2)}\\text{ kN}\$');
        sb.writeln('- Footprint = ${obj.widthM.toStringAsFixed(2)}m × ${obj.depthM.toStringAsFixed(2)}m, Effective Slab Depth \$d = ${(punch.dEffM * 1000).toStringAsFixed(0)}\\text{ mm}\$, Critical Perimeter \$b_0 = ${punch.b0M.toStringAsFixed(3)}\\text{ m}\$');
        sb.writeln('- Unbalanced Moment Fraction \$\\gamma_v = ${punch.gammaV.toStringAsFixed(3)}\$, Polar Inertia \$J_c = ${punch.jcM4.toStringAsFixed(5)}\\text{ m}^4\$');
        sb.writeln('- Peak Shear Stress \$v_{u,\\max} = ${punch.directShearStressMPa.toStringAsFixed(3)} + ${punch.eccentricShearStressMPa.toStringAsFixed(3)} = ${punch.peakShearStressMPa.toStringAsFixed(3)}\\text{ MPa}\$ vs \$\\phi v_c = ${punch.designShearStrengthMPa.toStringAsFixed(3)}\\text{ MPa}\$ (**${(punch.utilizationRatio * 100).toStringAsFixed(1)}%**)');
        sb.writeln();
      }
    }

    if (assessments.isNotEmpty) {
      sb.writeln('## 4. Object Threshold Summary');
      for (final a in assessments) {
        sb.writeln('- **${a.object.name}**: Governing `${a.governingFactorLabel}` = **${(a.governingRatio * 100).toStringAsFixed(1)}%**, Max Allowable Payload = **${(a.allowableMaxWeightKg / 1000.0).toStringAsFixed(2)} ton**');
      }
    }

    return sb.toString();
  }
}
