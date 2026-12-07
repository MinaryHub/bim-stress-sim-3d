import 'dart:ui';

import 'app_l10n.dart';

/// Engineering CAE stress contour colormap (Blue -> Cyan -> Green -> Yellow -> Orange -> Red).
class StressColormap {
  static const List<Color> stops = [
    Color(0xFF2563EB), // 0.00 - Very Low (Cobalt)
    Color(0xFF06B6D4), // 0.25 - Low (Cyan)
    Color(0xFF10B981), // 0.50 - Moderate Safe (Emerald)
    Color(0xFFFACC15), // 0.75 - Elevated (Yellow)
    Color(0xFFF97316), // 0.90 - Warning (Orange)
    Color(0xFFEF4444), // 1.00+ - Overstressed (Crimson)
  ];

  static const List<double> positions = [0.0, 0.25, 0.50, 0.75, 0.90, 1.0];

  /// Maps a normalized value t in [0, 1+] to a vivid CAE contour color.
  static Color sample(double t) {
    final v = t.clamp(0.0, 1.0);
    for (int i = 0; i < positions.length - 1; i++) {
      final p0 = positions[i];
      final p1 = positions[i + 1];
      if (v <= p1) {
        final localT = (v - p0) / (p1 - p0);
        return Color.lerp(stops[i], stops[i + 1], localT)!;
      }
    }
    return stops.last;
  }

  /// Semantic status color based on structural stress ratio.
  static Color statusColor(double ratio) {
    if (ratio > 1.0) return const Color(0xFFEF4444);
    if (ratio > 0.80) return const Color(0xFFF59E0B);
    return const Color(0xFF10B981);
  }

  static String statusLabel(double ratio) {
    if (ratio > 1.0) return tr('NG (Overstressed)', 'NG (응력 초과)');
    if (ratio > 0.80) return tr('Caution (>80%)', '주의 (80% 초과)');
    return tr('OK (Safe)', 'OK (안전)');
  }
}
