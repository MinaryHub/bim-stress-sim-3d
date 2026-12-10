import 'dart:math' as math;

import '../models/structural_models.dart';
import 'app_l10n.dart';
import 'fiber_pmm_and_src_checker.dart';

/// KDS 41 20 00 (RC Fiber), KDS 41 30 00 (Steel), and KDS 41 30 20 (SRC Composite) Member Design Code Checker.
class Kds41CodeChecker {
  static CodeCheckDetail evaluateMember({
    required BuildingConfig config,
    required MemberRole role,
    required SectionSpec section,
    required double lengthM,
    required double axialForceKN,
    required double maxMomentYKNm,
    required double maxMomentZKNm,
    required double maxShearKN,
    required double elasticDeflectionMm,
  }) {
    final mat = config.material;
    final isUls = config.loadCombination.isUltimate;

    if (config.system == StructuralSystem.src) {
      return FiberPmmAnalyzer.evaluateSrcCompositeKds413020(
        mat: mat,
        role: role,
        sec: section,
        lengthM: lengthM,
        rebarRatio: config.rcRebarRatio,
        puKN: axialForceKN.abs(),
        muyKNm: maxMomentYKNm.abs(),
        muzKNm: maxMomentZKNm.abs(),
        vuKN: maxShearKN.abs(),
        elasticDeflMm: elasticDeflectionMm,
        isUls: isUls,
      );
    }

    if (mat.isSteel) {
      return _checkSteelKds4130(
        mat: mat,
        role: role,
        sec: section,
        lengthM: lengthM,
        puKN: axialForceKN.abs(),
        muyKNm: maxMomentYKNm.abs(),
        muzKNm: maxMomentZKNm.abs(),
        vuKN: maxShearKN.abs(),
        elasticDeflMm: elasticDeflectionMm,
        isUls: isUls,
      );
    } else if (role == MemberRole.column) {
      return FiberPmmAnalyzer.evaluateRcColumnFiberPmm(
        mat: mat,
        sec: section,
        rebarRatio: config.rcRebarRatio,
        puKN: axialForceKN.abs(),
        muyKNm: maxMomentYKNm.abs(),
        muzKNm: maxMomentZKNm.abs(),
        vuKN: maxShearKN.abs(),
        elasticDeflMm: elasticDeflectionMm,
        isUls: isUls,
      );
    } else {
      return _checkConcreteKds4120(
        mat: mat,
        role: role,
        sec: section,
        rebarRatio: config.rcRebarRatio,
        puKN: axialForceKN.abs(),
        muyKNm: maxMomentYKNm.abs(),
        muzKNm: maxMomentZKNm.abs(),
        vuKN: maxShearKN.abs(),
        elasticDeflMm: elasticDeflectionMm,
        isUls: isUls,
      );
    }
  }

  /// KDS 41 30 00 Steel Structure Design (Buckling, LTB, Shear, H1-1 PMM Interaction).
  static CodeCheckDetail _checkSteelKds4130({
    required MaterialSpec mat,
    required MemberRole role,
    required SectionSpec sec,
    required double lengthM,
    required double puKN,
    required double muyKNm,
    required double muzKNm,
    required double vuKN,
    required double elasticDeflMm,
    required bool isUls,
  }) {
    final fy = mat.nominalStrengthMPa; // MPa
    final e = mat.elasticModulusMPa; // MPa
    final phi = isUls ? 0.90 : (1.0 / 1.67); // LRFD vs ASD

    // 1. Axial Flexural Buckling Capacity (phi * Pn)
    final rMin = math.min(sec.ryM, sec.rzM);
    final kFactor = role == MemberRole.column ? 1.0 : 1.0;
    final klr = (kFactor * lengthM) / math.max(rMin, 1e-4);
    final fe = (math.pi * math.pi * e) / (klr * klr); // MPa
    final fcr = (fy / fe <= 2.25)
        ? math.pow(0.658, fy / fe).toDouble() * fy
        : 0.877 * fe;
    final phiPnKN = phi * fcr * sec.areaM2 * 1000.0;

    // 2. Flexural Capacity with Lateral-Torsional Buckling (LTB)
    final mpKNm = fy * sec.zpxM3 * 1000.0;
    final mrKNm = 0.70 * fy * sec.zyM3 * 1000.0;
    // Beams have slab bracing every ~1/3 span; columns unbraced over full story height
    final lb = role == MemberRole.column ? lengthM : lengthM * 0.35;
    final lp = 1.76 * sec.rzM * math.sqrt(e / fy);
    final lr = 5.20 * sec.rzM * math.sqrt(e / (0.70 * fy));

    double mnY;
    bool ltbGoverned = false;
    if (lb <= lp) {
      mnY = mpKNm;
    } else if (lb <= lr) {
      ltbGoverned = true;
      mnY = mpKNm - (mpKNm - mrKNm) * ((lb - lp) / (lr - lp));
      mnY = math.min(mnY, mpKNm);
    } else {
      ltbGoverned = true;
      mnY = mrKNm * math.pow(lr / lb, 2).toDouble();
    }
    final phiMnY = phi * mnY;
    final phiMnZ = phi * fy * (sec.zzM3 * 1.15) * 1000.0;

    // 3. Web Shear Capacity (phi * Vn)
    final phiVnKN = phi * 0.60 * fy * sec.shearAreaM2 * 1000.0;

    // 4. KDS 41 30 00 H1-1a / H1-1b PMM Interaction
    final rP = puKN / math.max(phiPnKN, 1e-3);
    final rMy = muyKNm / math.max(phiMnY, 1e-3);
    final rMz = muzKNm / math.max(phiMnZ, 1e-3);
    final rM = rMy + rMz;
    final rV = vuKN / math.max(phiVnKN, 1e-3);

    final double pmm =
        (rP >= 0.20) ? (rP + (8.0 / 9.0) * rM) : (0.5 * rP + rM);

    String mode;
    if (rV >= pmm && rV >= rM) {
      mode = tr('Web Shear (φVn)', '전단강도 (Web Shear)');
    } else if (role == MemberRole.column) {
      mode = rP >= 0.20
          ? tr(
              'H1-1a PMM Interaction (KL/r=${klr.toStringAsFixed(0)})',
              'H1-1a PMM 조합 (KL/r=${klr.toStringAsFixed(0)})',
            )
          : tr('H1-1b PMM Interaction', 'H1-1b PMM 조합');
    } else {
      mode = ltbGoverned
          ? tr('Flexure (LTB Buckling)', '휨강도 (LTB 좌굴 반영)')
          : tr('Plastic Flexure (φMp)', '소성휨강도 (φMp)');
    }

    return CodeCheckDetail(
      codeStandard: tr('KDS 41 30 00 (Steel)', 'KDS 41 30 00 (강구조)'),
      governingMode: mode,
      axialCapacityKN: phiPnKN,
      momentCapacityKNm: phiMnY,
      shearCapacityKN: phiVnKN,
      flexureRatio: rM,
      shearRatio: rV,
      pmmRatio: pmm,
      longTermDeflectionMm: elasticDeflMm,
      formulaSummary:
          'φPn=${phiPnKN.toStringAsFixed(0)}kN, φMn=${phiMnY.toStringAsFixed(0)}kN·m, φVn=${phiVnKN.toStringAsFixed(0)}kN',
    );
  }

  /// KDS 41 20 00 Concrete Structure Design (Whitney Flexure, P-M Column, Shear, Branson Ie).
  static CodeCheckDetail _checkConcreteKds4120({
    required MaterialSpec mat,
    required MemberRole role,
    required SectionSpec sec,
    required double rebarRatio,
    required double puKN,
    required double muyKNm,
    required double muzKNm,
    required double vuKN,
    required double elasticDeflMm,
    required bool isUls,
  }) {
    final fck = mat.nominalStrengthMPa; // MPa
    const fyRebar = 400.0; // SD400 standard Korean reinforcing steel (MPa)
    final b = sec.widthM;
    final h = sec.heightM;
    final d = math.max(h - 0.06, h * 0.82); // effective depth (m)
    final ag = sec.areaM2;

    // Factor adjustment when checking under unfactored Service combination
    final svcScale = isUls ? 1.0 : 0.72;

    if (role == MemberRole.column) {
      // KDS 41 20 00 Tied Column P-M-M Interaction
      final rhoCol = math.max(rebarRatio, 0.015).clamp(0.01, 0.06);
      final ast = rhoCol * ag;
      const phiComp = 0.65;
      // Maximum design axial strength phi*Pn,max = 0.80 * phi * [0.85*fck*(Ag - Ast) + fy*Ast]
      final phiPnMax = svcScale *
          0.80 *
          phiComp *
          (0.85 * fck * (ag - ast) + fyRebar * ast) *
          1000.0;

      // Balanced point approximation for square/rect RC column
      final phiPb = svcScale * phiComp * (0.35 * 0.85 * fck * ag) * 1000.0;
      final phiMb = svcScale *
          phiComp *
          (0.14 * fck * b * h * h + 0.32 * ast * fyRebar * (h - 0.12)) *
          1000.0;
      final phiM0 =
          svcScale * 0.85 * (0.38 * ast * fyRebar * (h - 0.12)) * 1000.0;

      // Available moment capacity phi*Mn at current axial load Pu (piecewise linear P-M curve)
      double availM;
      if (puKN <= phiPb) {
        final t = puKN / math.max(phiPb, 1.0);
        availM = phiM0 + (phiMb - phiM0) * t;
      } else {
        final t = ((puKN - phiPb) / math.max(phiPnMax - phiPb, 1.0)).clamp(0.0, 1.5);
        availM = math.max(phiMb * (1.0 - t), phiMb * 0.08);
      }

      final mBiaxial = math.sqrt(muyKNm * muyKNm + muzKNm * muzKNm);
      final rP = puKN / math.max(phiPnMax, 1.0);
      final rM = mBiaxial / math.max(availM, 1.0);
      // Bresler / P-M radial utilization
      final pmm = math.max(rP, (puKN / math.max(phiPnMax, 1.0)) * 0.65 + rM * 0.85);

      // Column shear capacity phi*(Vc + Vs)
      final vcKN =
          (1.0 / 6.0) * math.sqrt(fck) * (1.0 + puKN / (14.0 * ag * 1000.0)) * b * d * 1000.0;
      final vsKN = 0.0020 * b * fyRebar * d * 1000.0;
      final phiVnKN = svcScale * 0.75 * (vcKN + vsKN);
      final rV = vuKN / math.max(phiVnKN, 1.0);

      final mode = rV > pmm
          ? tr('Column Shear (φVn)', '기둥 전단강도 (φVn)')
          : (rP > rM
              ? tr(
                  'P-M Axial Compression (ρ=${(rhoCol * 100).toStringAsFixed(1)}%)',
                  'P-M 축압축 지배 (ρ=${(rhoCol * 100).toStringAsFixed(1)}%)',
                )
              : tr('P-M Flexure-Compression Interaction', 'P-M 휨압축 상관도'));

      return CodeCheckDetail(
        codeStandard: 'KDS 41 20 00 (RC)',
        governingMode: mode,
        axialCapacityKN: phiPnMax,
        momentCapacityKNm: availM,
        shearCapacityKN: phiVnKN,
        flexureRatio: rM,
        shearRatio: rV,
        pmmRatio: pmm,
        longTermDeflectionMm: elasticDeflMm,
        formulaSummary:
            'φPn,max=${phiPnMax.toStringAsFixed(0)}kN, φMn(Pu)=${availM.toStringAsFixed(0)}kN·m',
      );
    } else {
      // KDS 41 20 00 RC Beam: Whitney stress block flexure + Shear + Branson Ie Long-term deflection
      final rhoBeam = rebarRatio.clamp(0.005, 0.025);
      final asArea = rhoBeam * b * d;
      final aDepth = (asArea * fyRebar) / (0.85 * fck * b);
      final mnKNm = asArea * fyRebar * math.max(d - 0.5 * aDepth, 0.5 * d) * 1000.0;
      final phiMnKNm = svcScale * 0.85 * mnKNm;

      // Shear: Vc + Vs (standard D10@200 stirrups => rho_v ~ 0.0022)
      final vcKN = (1.0 / 6.0) * math.sqrt(fck) * b * d * 1000.0;
      final vsKN = 0.0022 * b * fyRebar * d * 1000.0;
      final phiVnKN = svcScale * 0.75 * (vcKN + vsKN);

      final phiPnKN = svcScale * 0.65 * 0.85 * fck * ag * 1000.0;
      final rM = muyKNm / math.max(phiMnKNm, 1.0);
      final rV = vuKN / math.max(phiVnKN, 1.0);
      final rP = puKN / math.max(phiPnKN, 1.0);
      final pmm = rM + 0.5 * rP;

      // Branson Effective Moment of Inertia Ie & Long-term creep multiplier (lambda_delta)
      final frMPa = 0.63 * math.sqrt(fck);
      final mcrKNm = frMPa * sec.zyM3 * 1000.0;
      final maKNm = isUls ? muyKNm / 1.35 : muyKNm; // approximate service moment
      double ieOverIg = 1.0;
      if (maKNm > mcrKNm) {
        final ratio3 = math.pow(mcrKNm / maKNm, 3).toDouble();
        const icrOverIg = 0.38;
        ieOverIg = (ratio3 + (1.0 - ratio3) * icrOverIg).clamp(icrOverIg, 1.0);
      }
      // Instantaneous cracked + sustained 5-year creep/shrinkage factor (~1.55x on sustained part)
      final longTermDeflMm = (elasticDeflMm / ieOverIg) * 1.55;

      final mode = rV > pmm
          ? tr('RC Shear (φ(Vc+Vs))', 'RC 전단강도 (φ(Vc+Vs))')
          : tr(
              'RC Flexure (SD400 ρ=${(rhoBeam * 100).toStringAsFixed(1)}%)',
              'RC 휨강도 (SD400 ρ=${(rhoBeam * 100).toStringAsFixed(1)}%)',
            );

      return CodeCheckDetail(
        codeStandard: 'KDS 41 20 00 (RC)',
        governingMode: mode,
        axialCapacityKN: phiPnKN,
        momentCapacityKNm: phiMnKNm,
        shearCapacityKN: phiVnKN,
        flexureRatio: rM,
        shearRatio: rV,
        pmmRatio: pmm,
        longTermDeflectionMm: longTermDeflMm,
        formulaSummary:
            'φMn=${phiMnKNm.toStringAsFixed(0)}kN·m, φVn=${phiVnKN.toStringAsFixed(0)}kN, Ie/Ig=${ieOverIg.toStringAsFixed(2)}',
      );
    }
  }
}
