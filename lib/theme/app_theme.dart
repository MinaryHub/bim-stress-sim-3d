import 'package:material_ui/material_ui.dart';

/// Theme-aware semantic design tokens shared by every panel, sheet and dialog.
///
/// The token values resolve against the active [Brightness], which
/// [AppPaletteScope] keeps in sync with the [MaterialApp] theme. When the
/// brightness flips, the scope rebuilds its whole subtree (including `const`
/// widgets) so every token is re-read without losing any widget state.
///
/// The 3D viewport and CAD blueprint canvases intentionally keep their own
/// dark "engineering stage" colors in both themes.
abstract final class AppColors {
  static Brightness _brightness = Brightness.dark;

  static Brightness get brightness => _brightness;
  static bool get isDark => _brightness == Brightness.dark;

  // ignore: use_setters_to_change_properties
  static void setBrightness(Brightness value) => _brightness = value;

  // ---------------------------------------------------------------- surfaces
  static Color get bg =>
      isDark ? const Color(0xFF0A0F1C) : const Color(0xFFF1F4F9);
  static Color get panel =>
      isDark ? const Color(0xFF0C1322) : const Color(0xFFFFFFFF);
  static Color get panelRaised =>
      isDark ? const Color(0xFF0E1627) : const Color(0xFFFBFCFE);
  static Color get card =>
      isDark ? const Color(0xFF131D33) : const Color(0xFFF6F8FB);
  static Color get cardHigh =>
      isDark ? const Color(0xFF172238) : const Color(0xFFEDF1F7);
  static Color get sunken =>
      isDark ? const Color(0xFF0A101D) : const Color(0xFFEEF2F7);
  static Color get track =>
      isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
  static Color get border =>
      isDark ? const Color(0xFF24344F) : const Color(0xFFDCE3EC);
  static Color get borderStrong =>
      isDark ? const Color(0xFF334155) : const Color(0xFFC3CDDA);

  // -------------------------------------------------------------------- text
  static Color get textStrong =>
      isDark ? const Color(0xFFFFFFFF) : const Color(0xFF0F172A);
  static Color get textBright =>
      isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B);
  static Color get text =>
      isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
  static Color get textMuted =>
      isDark ? const Color(0xFF94A3B8) : const Color(0xFF5B6B82);
  static Color get textFaint =>
      isDark ? const Color(0xFF64748B) : const Color(0xFF8A97AB);

  // ----------------------------------------------------------------- accents
  static Color get accent =>
      isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
  static Color get accentStrong =>
      isDark ? const Color(0xFF0EA5E9) : const Color(0xFF0284C7);
  static Color get accentSoft =>
      isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1);
  static Color get success =>
      isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
  static Color get successText =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
  static Color get successSoft =>
      isDark ? const Color(0xFFA7F3D0) : const Color(0xFF065F46);
  static Color get warning =>
      isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
  static Color get warningSoft =>
      isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E);
  static Color get yellow =>
      isDark ? const Color(0xFFFACC15) : const Color(0xFFCA8A04);
  static Color get orange =>
      isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
  static Color get orangeStrong =>
      isDark ? const Color(0xFFF97316) : const Color(0xFFEA580C);
  static Color get danger =>
      isDark ? const Color(0xFFEF4444) : const Color(0xFFDC2626);
  static Color get dangerText =>
      isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  static Color get rose =>
      isDark ? const Color(0xFFFF4D6D) : const Color(0xFFE11D48);
  static Color get roseStrong =>
      isDark ? const Color(0xFFF43F5E) : const Color(0xFFE11D48);
  static Color get violet =>
      isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);
  static Color get purple =>
      isDark ? const Color(0xFFC084FC) : const Color(0xFF9333EA);
  static Color get magenta =>
      isDark ? const Color(0xFFE879F9) : const Color(0xFFC026D3);
  static Color get magentaStrong =>
      isDark ? const Color(0xFFD946EF) : const Color(0xFFC026D3);
  static Color get pinkSoft =>
      isDark ? const Color(0xFFF0ABFC) : const Color(0xFFA21CAF);

  /// Translucent glass fill used by floating HUD cards.
  static Color get glass =>
      isDark ? const Color(0xE00E1729) : const Color(0xEEFFFFFF);

  /// Status color for a KDS 41 utilization ratio (OK / caution / NG).
  static Color status(double ratio) {
    if (ratio > 1.0) return danger;
    if (ratio > 0.80) return warning;
    return success;
  }
}

/// Spacing / radius scale used across the app.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
}

/// Global theme mode controller (Dark / Light / System) shared by the app shell.
class AppThemeController {
  AppThemeController._();

  static final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.dark);

  static void cycle() {
    mode.value = switch (mode.value) {
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
      ThemeMode.system => ThemeMode.dark,
    };
  }

  static String label(ThemeMode m) => switch (m) {
        ThemeMode.dark => '다크',
        ThemeMode.light => '라이트',
        ThemeMode.system => '시스템',
      };

  static IconData icon(ThemeMode m) => switch (m) {
        ThemeMode.dark => Icons.dark_mode_rounded,
        ThemeMode.light => Icons.light_mode_rounded,
        ThemeMode.system => Icons.brightness_auto_rounded,
      };

  static ThemeMode fromName(String? name) => ThemeMode.values.firstWhere(
        (m) => m.name == name,
        orElse: () => ThemeMode.dark,
      );
}

/// Keeps [AppColors] in sync with the ambient [Theme] and rebuilds the whole
/// subtree (state preserved) whenever the brightness flips.
class AppPaletteScope extends StatefulWidget {
  final Widget child;

  const AppPaletteScope({super.key, required this.child});

  @override
  State<AppPaletteScope> createState() => _AppPaletteScopeState();
}

class _AppPaletteScopeState extends State<AppPaletteScope> {
  Brightness? _last;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    AppColors.setBrightness(brightness);
    if (_last != null && _last != brightness) {
      void rebuild(Element el) {
        el.markNeedsBuild();
        el.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    }
    _last = brightness;
    return widget.child;
  }
}

/// Material 3 theme for BIM StressSim 3D (engineering dark + clean light).
abstract final class AppTheme {
  static const List<String> fontFallback = [
    'Pretendard',
    'Noto Sans KR',
    'Noto Sans CJK KR',
    'Malgun Gothic',
    'Apple SD Gothic Neo',
    'Roboto',
  ];

  static const Color seed = Color(0xFF0EA5E9);

  static final ThemeData dark = _build(Brightness.dark);
  static final ThemeData light = _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    // Resolve token values for the requested brightness without touching the
    // currently active palette.
    final previous = AppColors.brightness;
    AppColors.setBrightness(brightness);
    try {
      final c = _TokenSnapshot.capture();
      final scheme = ColorScheme.fromSeed(
        seedColor: seed,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: isDark ? const Color(0xFF00283D) : Colors.white,
        primaryContainer:
            isDark ? const Color(0xFF0C3A55) : const Color(0xFFD7EEFB),
        onPrimaryContainer:
            isDark ? const Color(0xFFBAE6FD) : const Color(0xFF07344F),
        secondary: c.success,
        onSecondary: Colors.white,
        tertiary: c.violet,
        error: c.dangerText,
        onError: Colors.white,
        surface: c.panel,
        onSurface: c.textBright,
        onSurfaceVariant: c.textMuted,
        surfaceContainerLowest: c.bg,
        surfaceContainerLow: c.panelRaised,
        surfaceContainer: c.card,
        surfaceContainerHigh: c.cardHigh,
        surfaceContainerHighest: c.track,
        outline: c.borderStrong,
        outlineVariant: c.border,
        surfaceTint: Colors.transparent,
        shadow: Colors.black,
      );

      final base = ThemeData(
        useMaterial3: true,
        brightness: brightness,
        colorScheme: scheme,
        fontFamilyFallback: fontFallback,
        visualDensity: VisualDensity.standard,
      );

      final textTheme = base.textTheme
          .copyWith(
            titleLarge: base.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
            titleMedium: base.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            titleSmall: base.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            labelLarge: base.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          )
          .apply(
            bodyColor: c.text,
            displayColor: c.textStrong,
            fontFamilyFallback: fontFallback,
          );

      final rounded10 = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      );

      return base.copyWith(
        scaffoldBackgroundColor: c.bg,
        canvasColor: c.panel,
        cardColor: c.card,
        dividerColor: c.border,
        textTheme: textTheme,
        splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
        appBarTheme: AppBarTheme(
          backgroundColor: c.panelRaised,
          foregroundColor: c.textBright,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: IconThemeData(color: c.text, size: 20),
          actionsIconTheme: IconThemeData(color: c.text, size: 20),
          titleTextStyle: textTheme.titleMedium?.copyWith(
            color: c.textStrong,
          ),
        ),
        cardTheme: CardThemeData(
          color: c.card,
          elevation: 0,
          margin: EdgeInsets.zero,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            side: BorderSide(color: c.border),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: c.panel,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg + 2),
            side: BorderSide(color: c.border),
          ),
          titleTextStyle: textTheme.titleMedium?.copyWith(
            color: c.textStrong,
            fontWeight: FontWeight.w800,
          ),
          contentTextStyle: textTheme.bodyMedium?.copyWith(color: c.text),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: c.panel,
          surfaceTintColor: Colors.transparent,
          modalBackgroundColor: c.panel,
          dragHandleColor: c.borderStrong,
          showDragHandle: false,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: c.sunken,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          labelStyle: TextStyle(color: c.textMuted),
          floatingLabelStyle: TextStyle(color: c.accent),
          hintStyle: TextStyle(color: c.textFaint),
          helperStyle: TextStyle(color: c.textMuted),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: c.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: c.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: c.accent, width: 1.6),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: c.dangerText),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: rounded10,
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            shape: rounded10,
            elevation: 0,
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: rounded10,
            foregroundColor: c.text,
            side: BorderSide(color: c.border),
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            shape: rounded10,
            foregroundColor: c.accent,
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: c.text,
            disabledForegroundColor: c.textFaint.withValues(alpha: 0.6),
            highlightColor: c.accent.withValues(alpha: 0.12),
          ),
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: c.accentStrong,
          foregroundColor: Colors.white,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: c.card,
          selectedColor: c.accent.withValues(alpha: isDark ? 0.24 : 0.14),
          side: BorderSide(color: c.border),
          checkmarkColor: c.accent,
          labelStyle: TextStyle(color: c.text, fontSize: 11.5),
          secondaryLabelStyle: TextStyle(color: c.accent, fontSize: 11.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: SegmentedButton.styleFrom(
            backgroundColor: c.sunken,
            foregroundColor: c.text,
            selectedBackgroundColor: c.accentStrong,
            selectedForegroundColor: Colors.white,
            side: BorderSide(color: c.border),
            shape: rounded10,
          ),
        ),
        sliderTheme: SliderThemeData(
          trackHeight: 3.5,
          activeTrackColor: c.accent,
          inactiveTrackColor: c.track,
          thumbColor: c.accent,
          overlayColor: c.accent.withValues(alpha: 0.14),
          valueIndicatorColor: c.cardHigh,
          valueIndicatorTextStyle: TextStyle(
            color: c.textStrong,
            fontWeight: FontWeight.w700,
          ),
          showValueIndicator: ShowValueIndicator.onDrag,
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Colors.white : c.textMuted,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.accentStrong : c.track,
          ),
          trackOutlineColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? Colors.transparent
                : c.borderStrong,
          ),
        ),
        checkboxTheme: CheckboxThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          side: BorderSide(color: c.borderStrong, width: 1.5),
        ),
        tooltipTheme: TooltipThemeData(
          waitDuration: const Duration(milliseconds: 450),
          textStyle: TextStyle(
            color: c.textStrong,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
          decoration: BoxDecoration(
            color: c.cardHigh,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.borderStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: c.cardHigh,
          contentTextStyle: TextStyle(color: c.textStrong, fontSize: 13),
          actionTextColor: c.accent,
          elevation: 6,
          width: null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.border),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: c.panelRaised,
          surfaceTintColor: Colors.transparent,
          indicatorColor: c.accent.withValues(alpha: isDark ? 0.22 : 0.16),
          height: 66,
          elevation: 0,
          labelTextStyle: WidgetStateProperty.resolveWith(
            (s) => TextStyle(
              fontSize: 11.5,
              fontWeight:
                  s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? c.accent : c.textMuted,
            ),
          ),
          iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(
              size: 22,
              color: s.contains(WidgetState.selected) ? c.accent : c.textMuted,
            ),
          ),
        ),
        navigationRailTheme: NavigationRailThemeData(
          backgroundColor: c.panelRaised,
          indicatorColor: c.accent.withValues(alpha: isDark ? 0.22 : 0.16),
          selectedIconTheme: IconThemeData(color: c.accent, size: 22),
          unselectedIconTheme: IconThemeData(color: c.textMuted, size: 22),
          selectedLabelTextStyle: TextStyle(
            color: c.accent,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
          unselectedLabelTextStyle: TextStyle(
            color: c.textMuted,
            fontSize: 11.5,
          ),
        ),
        drawerTheme: DrawerThemeData(
          backgroundColor: c.panel,
          surfaceTintColor: Colors.transparent,
        ),
        dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
        listTileTheme: ListTileThemeData(
          iconColor: c.textMuted,
          textColor: c.text,
          dense: true,
          shape: rounded10,
        ),
        expansionTileTheme: ExpansionTileThemeData(
          iconColor: c.accent,
          collapsedIconColor: c.textMuted,
          textColor: c.textStrong,
          collapsedTextColor: c.text,
          shape: const Border(),
          collapsedShape: const Border(),
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: c.accent,
          linearTrackColor: c.track,
          circularTrackColor: c.track,
        ),
        scrollbarTheme: ScrollbarThemeData(
          radius: const Radius.circular(8),
          thickness: WidgetStateProperty.all(6),
          thumbColor: WidgetStateProperty.all(
            c.textFaint.withValues(alpha: 0.45),
          ),
        ),
        tabBarTheme: TabBarThemeData(
          labelColor: c.accent,
          unselectedLabelColor: c.textMuted,
          indicatorColor: c.accent,
          dividerColor: c.border,
          indicatorSize: TabBarIndicatorSize.label,
          labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
          unselectedLabelStyle: const TextStyle(fontSize: 12.5),
        ),
        popupMenuTheme: PopupMenuThemeData(
          color: c.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.border),
          ),
          textStyle: TextStyle(color: c.text, fontSize: 13),
        ),
        menuTheme: MenuThemeData(
          style: MenuStyle(
            backgroundColor: WidgetStateProperty.all(c.card),
            surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          ),
        ),
        badgeTheme: const BadgeThemeData(
          textStyle: TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
        ),
      );
    } finally {
      AppColors.setBrightness(previous);
    }
  }
}

/// Immutable snapshot of token values for one brightness (used while building
/// [ThemeData] so the global palette is never left in the wrong state).
class _TokenSnapshot {
  final Color bg, panel, panelRaised, card, cardHigh, sunken, track;
  final Color border, borderStrong;
  final Color textStrong, textBright, text, textMuted, textFaint;
  final Color accent, accentStrong, success, violet, dangerText;

  const _TokenSnapshot({
    required this.bg,
    required this.panel,
    required this.panelRaised,
    required this.card,
    required this.cardHigh,
    required this.sunken,
    required this.track,
    required this.border,
    required this.borderStrong,
    required this.textStrong,
    required this.textBright,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.accentStrong,
    required this.success,
    required this.violet,
    required this.dangerText,
  });

  factory _TokenSnapshot.capture() => _TokenSnapshot(
        bg: AppColors.bg,
        panel: AppColors.panel,
        panelRaised: AppColors.panelRaised,
        card: AppColors.card,
        cardHigh: AppColors.cardHigh,
        sunken: AppColors.sunken,
        track: AppColors.track,
        border: AppColors.border,
        borderStrong: AppColors.borderStrong,
        textStrong: AppColors.textStrong,
        textBright: AppColors.textBright,
        text: AppColors.text,
        textMuted: AppColors.textMuted,
        textFaint: AppColors.textFaint,
        accent: AppColors.accent,
        accentStrong: AppColors.accentStrong,
        success: AppColors.success,
        violet: AppColors.violet,
        dangerText: AppColors.dangerText,
      );
}
