import 'package:material_ui/material_ui.dart';

import 'screens/simulator_home.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BimStressSimApp());
}

class BimStressSimApp extends StatelessWidget {
  final bool enableAutoUpdateCheck;

  /// Runs FEM re-analysis in a background isolate (`compute`) so sliders and
  /// gestures never block the UI thread. Widget tests run synchronously.
  final bool backgroundAnalysis;

  const BimStressSimApp({
    super.key,
    this.enableAutoUpdateCheck = true,
    this.backgroundAnalysis = true,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppThemeController.mode,
      builder: (context, mode, _) => MaterialApp(
        title: 'BIM StressSim 3D - 건축 구조 내부하중 응력 시뮬레이터',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: mode,
        // Tokens snap with the brightness, so skip the cross-fade lerp.
        themeAnimationDuration: Duration.zero,
        builder: (context, child) =>
            AppPaletteScope(child: child ?? const SizedBox.shrink()),
        home: SimulatorHomeScreen(
          enableAutoUpdateCheckOnStart: enableAutoUpdateCheck,
          backgroundAnalysis: backgroundAnalysis,
        ),
      ),
    );
  }
}
