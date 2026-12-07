import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/engine/app_l10n.dart';
import 'package:bim_stress_sim/engine/version_manager.dart';
import 'package:bim_stress_sim/main.dart';

void main() {
  setUp(() => AppL10n.setLang(AppLang.en));
  tearDown(() => AppL10n.setLang(AppLang.en));

  testWidgets(
      'Desktop CAE 3-pane layout defaults to English and supports blueprint specs, object threshold dashboard, detail config & version manager',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    expect(AppL10n.lang, equals(AppLang.en));
    expect(
      find.text('BIM StressSim 3D v${AppVersionInfo.currentVersion}'),
      findsOneWidget,
    );
    expect(find.text('BEP QA/QC Verification Gates (1~3)'), findsOneWidget);
    expect(find.text('Before / After Comparison (What-if)'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Core Shear Wall (2D Q4 Shell) Check'),
      find.byType(ListView).last,
      const Offset(0, -180),
    );
    expect(find.text('Core Shear Wall (2D Q4 Shell) Check'), findsOneWidget);

    // 1. Click a blueprint linked structural spec chip (250mm slab) & place MRI object
    expect(
      find.text('1. Import Blueprint & Apply Structural Specs'),
      findsOneWidget,
    );
    await tester.tap(find.text('250mm'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.textContaining('MRI Medical Scanner').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('MRI Medical Scanner').first);
    await tester.pumpAndSettle();

    // Verify real-time threshold proximity dashboard appears immediately
    await tester.ensureVisible(find.text('Max Allowable (100%)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Real-Time Threshold Diagnosis'), findsOneWidget);
    expect(find.text('Max Allowable (100%)'), findsOneWidget);

    // 2. Switch left sidebar to Structure and verify IFC 4.3 importer button
    await tester.tap(find.text('Structure'));
    await tester.pumpAndSettle();
    expect(find.text('IFC 4.3'), findsOneWidget);

    // 3. Open Version & Auto-Update Manager Dialog
    await tester.tap(find.textContaining('v${AppVersionInfo.currentVersion} • Rev'));
    await tester.pumpAndSettle();
    expect(find.text('Version & Auto-Update'), findsOneWidget);

    await tester.tap(find.text('Model Revisions'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Save Current BIM Revision'));
    await tester.pumpAndSettle();
    expect(find.textContaining('P02'), findsWidgets);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    // 4. Verify Non-Expert Plain-Language Guide expands cleanly (scroll right pane back to top)
    await tester.dragUntilVisible(
      find.textContaining('Plain-Language Verdict:'),
      find.byType(ListView).last,
      const Offset(0, 220),
    );
    expect(find.textContaining('Plain-Language Verdict:'), findsOneWidget);
    await tester.tap(find.textContaining('Show Analogies ('));
    await tester.pumpAndSettle();
    expect(
      find.text('Key Safety Indicators (Everyday Analogies)'),
      findsOneWidget,
    );

    // 5. Open Commercial Engineering Lab (Plate FEM / Modal / Envelope / Moving Path)
    await tester.tap(find.text('Eng. Lab'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2D Mindlin-Reissner Q4 Plate Shell'), findsOneWidget);
    await tester.tap(find.text('Modal·Vibration'));
    await tester.pumpAndSettle();
    expect(find.text('Floor Vertical Natural Freq.'), findsOneWidget);
    await tester.tap(find.text('All Envelope'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run All LC1~LC7 Envelope Analysis'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Governing:'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
  });

  testWidgets(
      '1-tap EN/KO language toggle switches Desktop & Mobile UI and recomputed reports immediately',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    // Default is English
    expect(AppL10n.lang, equals(AppLang.en));
    expect(find.text('Objects·Plan'), findsOneWidget);
    expect(find.text('Eng. Lab'), findsOneWidget);
    expect(find.textContaining('Plain-Language Verdict:'), findsOneWidget);

    // Tap language toggle -> switches to Korean
    await tester.tap(find.byKey(const Key('languageToggleButton')));
    await tester.pumpAndSettle();

    expect(AppL10n.lang, equals(AppLang.ko));
    expect(find.text('사물·도면'), findsOneWidget);
    expect(find.text('정밀해석실'), findsOneWidget);
    expect(find.textContaining('비전문가 쉬운 판정:'), findsOneWidget);
    expect(find.text('BEP QA/QC 검증 게이트 (Gate 1~3)'), findsOneWidget);

    // Tap again -> switches back to English
    await tester.tap(find.byKey(const Key('languageToggleButton')));
    await tester.pumpAndSettle();

    expect(AppL10n.lang, equals(AppLang.en));
    expect(find.text('Objects·Plan'), findsOneWidget);
    expect(find.text('Eng. Lab'), findsOneWidget);
    expect(find.textContaining('Plain-Language Verdict:'), findsOneWidget);
  });

  testWidgets(
      'Android Mobile navigation bar, object/blueprint tab, quick pills, immersive 3D, language toggle & member sheet work cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    // 5 Bottom navigation bar destinations in English & prominent version display on Mobile
    expect(find.text('3D View'), findsOneWidget);
    expect(find.text('Objects'), findsOneWidget);
    expect(find.text('Model'), findsOneWidget);
    expect(find.text('KDS·QA'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('v${AppVersionInfo.currentVersion}'), findsWidgets);
    expect(
      find.textContaining('Build ${AppVersionInfo.buildNumber}'),
      findsWidgets,
    );

    // Mobile 1-tap EN/KO toggle in AppBar
    await tester.tap(find.byKey(const Key('languageToggleButton')));
    await tester.pumpAndSettle();
    expect(find.text('3D 해석뷰'), findsOneWidget);
    expect(find.text('사물·도면'), findsOneWidget);
    await tester.tap(find.byKey(const Key('languageToggleButton')));
    await tester.pumpAndSettle();
    expect(find.text('3D View'), findsOneWidget);

    // Mobile Quick View & Load Pill Bar + One-Tap Easy Guide Sheet inside 3D tab
    expect(find.text('Ratio'), findsOneWidget);
    expect(find.text('BMD 3D'), findsOneWidget);
    await tester.tap(find.text('Easy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Plain-Language Structural Guide'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('BMD 3D'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bending Moment'), findsWidgets);

    // Toggle Immersive Fullscreen 3D Mode (also shows version) and exit back
    await tester.tap(find.byTooltip('Fullscreen 3D Focus View'));
    await tester.pumpAndSettle();
    expect(find.text('Exit Fullscreen'), findsOneWidget);
    expect(
      find.text('${AppVersionInfo.appName} v${AppVersionInfo.currentVersion}'),
      findsOneWidget,
    );
    expect(find.text('3D View'), findsNothing);
    await tester.tap(find.text('Exit Fullscreen'));
    await tester.pumpAndSettle();
    expect(find.text('3D View'), findsOneWidget);

    // Switch to Mobile 'Objects' tab and place an object
    await tester.tap(find.text('Objects'));
    await tester.pumpAndSettle();
    expect(
      find.text('1. Import Blueprint & Apply Structural Specs'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.textContaining('MRI Medical Scanner').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('MRI Medical Scanner').first);
    await tester.pumpAndSettle();

    // Tap critical member pill in AppBar to jump to 3D and open Mobile Member Sheet
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.my_location_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1-Tap Section Upgrade & Override'), findsOneWidget);
    await tester.ensureVisible(find.text('Upgrade +1 Step'));
    await tester.tap(find.text('Upgrade +1 Step'));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.text('1-Tap Section Upgrade & Override'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsOneWidget);

    // Switch bottom navigation tabs
    await tester.tap(find.text('KDS·QA'));
    await tester.pumpAndSettle();
    expect(find.text('BEP QA/QC Verification Gates (1~3)'), findsOneWidget);

    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.text('Save File'), findsOneWidget);
  });
}
