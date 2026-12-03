import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';

import 'package:bim_stress_sim/main.dart';

void main() {
  testWidgets('Desktop CAE 3-pane v2.0 layout renders, captures baseline, and switches presets', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp());
    await tester.pumpAndSettle();

    expect(find.text('BIM StressSim 3D v3.0'), findsOneWidget);
    expect(find.text('BEP QA/QC 검증 게이트 (Gate 1~3)'), findsOneWidget);
    expect(find.text('보강 전/후 대안 비교 (What-if)'), findsOneWidget);
    expect(find.text('코어 전단벽 (2D Q4 Shell) 전단 검토'), findsOneWidget);
    expect(find.text('IFC 4.3'), findsOneWidget);

    // Capture baseline snapshot before switching preset
    await tester.tap(find.text('현재안 스냅샷 저장 (보강 전 기준)'));
    await tester.pumpAndSettle();
    expect(find.text('비교 해제'), findsOneWidget);

    // Switch to Steel Commercial 4F preset
    await tester.tap(find.text('4층 철골(H형강) 상업·오피스'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SM355'), findsWidgets);
  });

  testWidgets('Android Mobile navigation bar v2.0 layout renders and switches tabs cleanly', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp());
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
