import 'package:material_ui/material_ui.dart';

import 'engine/app_l10n.dart';
import 'screens/simulator_home.dart';
import 'theme/ui_tokens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BimStressSimApp());
}

class BimStressSimApp extends StatelessWidget {
  final bool enableAutoUpdateCheck;

  const BimStressSimApp({
    super.key,
    this.enableAutoUpdateCheck = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: UiTokens.accentSolid,
      brightness: Brightness.dark,
      surface: UiTokens.bgChrome,
    ).copyWith(
      primary: UiTokens.accentSolid,
      onPrimary: Colors.white,
      secondary: UiTokens.accent,
      surface: UiTokens.bgChrome,
      surfaceContainerHighest: UiTokens.bgSubtle,
      outline: UiTokens.borderHairline,
      outlineVariant: UiTokens.borderHairline,
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(UiTokens.controlRadius),
    );

    return ValueListenableBuilder<AppLang>(
      valueListenable: AppL10n.notifier,
      builder: (context, lang, _) {
        return MaterialApp(
          title: tr(
            'BIM StressSim 3D - 3D Structural Stress & Load Simulator',
            'BIM StressSim 3D - 건축 구조 내부하중 응력 시뮬레이터',
          ),
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: scheme,
            scaffoldBackgroundColor: UiTokens.bgCanvas,
            cardColor: UiTokens.bgCard,
            dividerColor: UiTokens.borderHairline,
            fontFamily: 'Roboto',
            fontFamilyFallback: const [
              'Noto Sans KR',
              'Noto Serif CJK KR',
              'Malgun Gothic',
              'Apple SD Gothic Neo',
              'Roboto',
            ],
            dividerTheme: const DividerThemeData(
              color: UiTokens.borderHairline,
              thickness: 1,
              space: 1,
            ),
            chipTheme: ChipThemeData(
              backgroundColor: UiTokens.bgSubtle,
              selectedColor: UiTokens.accentSolid.withValues(alpha: 0.18),
              side: const BorderSide(color: UiTokens.borderHairline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(UiTokens.controlRadius),
              ),
              labelStyle: const TextStyle(
                color: UiTokens.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                shape: controlShape,
                elevation: 0,
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                shape: controlShape,
                side: const BorderSide(color: UiTokens.borderStrong),
                foregroundColor: UiTokens.textPrimary,
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                shape: controlShape,
                foregroundColor: UiTokens.textSecondary,
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            sliderTheme: SliderThemeData(
              trackHeight: 2.5,
              activeTrackColor: UiTokens.accentSolid,
              inactiveTrackColor: UiTokens.bgSubtle,
              thumbColor: UiTokens.textPrimary,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              overlayColor: UiTokens.accent.withValues(alpha: 0.16),
            ),
            segmentedButtonTheme: SegmentedButtonThemeData(
              style: ButtonStyle(
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(UiTokens.controlRadius),
                  ),
                ),
                side: const WidgetStatePropertyAll(
                  BorderSide(color: UiTokens.borderHairline),
                ),
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return UiTokens.bgSubtle;
                  }
                  return Colors.transparent;
                }),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return UiTokens.textPrimary;
                  }
                  return UiTokens.textSecondary;
                }),
                textStyle: const WidgetStatePropertyAll(
                  TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: UiTokens.bgCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: UiTokens.borderStrong),
              ),
            ),
            snackBarTheme: SnackBarThemeData(
              backgroundColor: UiTokens.bgSubtle,
              contentTextStyle: const TextStyle(
                color: UiTokens.textPrimary,
                fontSize: 12,
              ),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: UiTokens.borderStrong),
              ),
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: UiTokens.bgChrome,
              indicatorColor: UiTokens.accentSolid.withValues(alpha: 0.18),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              labelTextStyle: WidgetStateProperty.resolveWith((states) {
                final selected = states.contains(WidgetState.selected);
                return TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? UiTokens.accent : UiTokens.textSecondary,
                );
              }),
              iconTheme: WidgetStateProperty.resolveWith((states) {
                final selected = states.contains(WidgetState.selected);
                return IconThemeData(
                  size: 20,
                  color: selected ? UiTokens.accent : UiTokens.textSecondary,
                );
              }),
            ),
          ),
          home: SimulatorHomeScreen(
            enableAutoUpdateCheckOnStart: enableAutoUpdateCheck,
          ),
        );
      },
    );
  }
}
