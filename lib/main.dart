import 'package:material_ui/material_ui.dart';

import 'screens/simulator_home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BimStressSimApp());
}

class BimStressSimApp extends StatelessWidget {
  const BimStressSimApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0EA5E9),
      brightness: Brightness.dark,
      surface: const Color(0xFF0A0F1C),
    );

    return MaterialApp(
      title: 'BIM StressSim 3D - 건축 구조 내부하중 응력 시뮬레이터',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF0A0F1C),
        cardColor: const Color(0xFF111A2E),
        fontFamilyFallback: const [
          'Noto Sans KR',
          'Malgun Gothic',
          'Apple SD Gothic Neo',
          'Roboto',
        ],
      ),
      home: const SimulatorHomeScreen(),
    );
  }
}
