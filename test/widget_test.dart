import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/main.dart';

void main() {
  testWidgets('Desktop CAE 3-pane v3.1 layout renders, opens version manager, and switches presets', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    expect(find.text('BIM StressSim 3D v3.1.0'), findsOneWidget);
    expect(find.text('BEP QA/QC 검증 게이트 (Gate 1~3)'), findsOneWidget);
    expect(find.text('보강 전/후 대안 비교 (What-if)'), findsOneWidget);
    expect(find.text('코어 전단벽 (2D Q4 Shell) 전단 검토'), findsOneWidget);
    expect(find.text('IFC 4.3'), findsOneWidget);

    // Open Version & Auto-Update Manager Dialog
    await tester.tap(find.textContaining('v3.1.0 • 리비전'));
    await tester.pumpAndSettle();
    expect(find.text('버전 관리 · 자동 업데이트'), findsOneWidget);

    // Switch to Model Revision tab and commit a new revision
    await tester.tap(find.text('모델 리비전'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('현재 BIM 모델 리비전 저장'));
    await tester.pumpAndSettle();
    expect(find.textContaining('P02'), findsWidgets);

    // Close dialog
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
  });

  testWidgets('Android Mobile navigation bar v3.1 layout renders and switches tabs cleanly', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    expect(find.text('3D 해석뷰'), findsOneWidget);
    expect(find.text('건물·하중'), findsOneWidget);
    expect(find.text('KDS·QA'), findsOneWidget);
    expect(find.text('내보내기'), findsOneWidget);

    await tester.tap(find.text('KDS·QA'));
    await tester.pumpAndSettle();
    expect(find.text('BEP QA/QC 검증 게이트 (Gate 1~3)'), findsOneWidget);

    await tester.tap(find.text('내보내기'));
    await tester.pumpAndSettle();
    expect(find.text('파일 저장'), findsOneWidget);
  });
}
