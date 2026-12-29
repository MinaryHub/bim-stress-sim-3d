import 'package:material_ui/material_ui.dart';

/// Unified minimal dark-slate design tokens for BIM StressSim 3D.
/// Keeps surfaces calm and matte, limits borders to crisp 1px hairlines,
/// and reserves color accents strictly for active states, primary CTAs,
/// and semantic structural verdicts.
abstract final class UiTokens {
  // Surfaces
  static const Color bgCanvas = Color(0xFF080C14);
  static const Color bgChrome = Color(0xFF0C121E);
  static const Color bgCard = Color(0xFF121929);
  static const Color bgSubtle = Color(0xFF172033);
  static const Color bgGlass = Color(0xD60C121E);

  // Hairline borders & dividers
  static const Color borderHairline = Color(0x14FFFFFF); // white @ 8%
  static const Color borderStrong = Color(0x24FFFFFF); // white @ 14%

  // Typography colors
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  // Accents & semantic status
  static const Color accent = Color(0xFF38BDF8);
  static const Color accentSolid = Color(0xFF0EA5E9);
  static const Color safe = Color(0xFF10B981);
  static const Color safeText = Color(0xFF34D399);
  static const Color warn = Color(0xFFF59E0B);
  static const Color warnText = Color(0xFFFBBF24);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerText = Color(0xFFF87171);

  // Radii
  static const double cardRadius = 12.0;
  static const double controlRadius = 8.0;
  static const double pillRadius = 999.0;

  // Standard card decoration
  static BoxDecoration cardDecoration({
    Color? color,
    Color? borderColor,
    double radius = cardRadius,
  }) {
    return BoxDecoration(
      color: color ?? bgCard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? borderHairline),
    );
  }

  // Translucent floating 3D viewport HUD decoration
  static BoxDecoration glassHudDecoration({
    Color? borderColor,
    double radius = 10.0,
  }) {
    return BoxDecoration(
      color: bgGlass,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? borderHairline),
    );
  }

  // Subtle vertical hairline divider for toolbars / AppBars
  static Widget vDivider({double height = 18}) {
    return Container(
      width: 1,
      height: height,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: borderHairline,
    );
  }
}
