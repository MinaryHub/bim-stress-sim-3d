import 'package:material_ui/material_ui.dart';

import 'engine/app_l10n.dart';
import 'screens/simulator_home.dart';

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
      seedColor: const Color(0xFF0EA5E9),
      brightness: Brightness.dark,
      surface: const Color(0xFF0A0F1C),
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
            scaffoldBackgroundColor: const Color(0xFF0A0F1C),
            cardColor: const Color(0xFF111A2E),
            fontFamily: 'Roboto',
            fontFamilyFallback: const [
              'Noto Sans KR',
              'Noto Serif CJK KR',
              'Malgun Gothic',
              'Apple SD Gothic Neo',
              'Roboto',
            ],
          ),
          home: SimulatorHomeScreen(
            enableAutoUpdateCheckOnStart: enableAutoUpdateCheck,
          ),
        );
      },
    );
  }
}
