import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/main.dart';

void main() {
  testWidgets(
      'Desktop CAE 3-pane v3.1 layout renders, opens version manager, and switches presets',
      (tester) async {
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

  testWidgets(
      'Android Mobile navigation bar, quick pills, immersive 3D, field FAB & member sheet work cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    // Bottom navigation bar destinations
    expect(find.text('3D 해석뷰'), findsOneWidget);
    expect(find.text('건물·하중'), findsOneWidget);
    expect(find.text('KDS·QA'), findsOneWidget);
    expect(find.text('내보내기'), findsOneWidget);

    // Mobile Quick View & Load Pill Bar inside 3D tab
    expect(find.text('검토비'), findsOneWidget);
    expect(find.text('BMD 3D'), findsOneWidget);
    await tester.tap(find.text('BMD 3D'));
    await tester.pumpAndSettle();
    expect(find.textContaining('휨모멘트도'), findsWidgets);

    // Toggle Immersive Fullscreen 3D Mode and exit back
    await tester.tap(find.byTooltip('전체화면 3D 집중 보기'));
    await tester.pumpAndSettle();
    expect(find.text('전체화면 종료'), findsOneWidget);
    expect(find.text('3D 해석뷰'), findsNothing);
    await tester.tap(find.text('전체화면 종료'));
    await tester.pumpAndSettle();
    expect(find.text('3D 해석뷰'), findsOneWidget);

    // Open Mobile Quick Field Action Sheet via FAB and place a quick point load
    await tester.tap(find.byTooltip('현장 빠른 작업'));
    await tester.pumpAndSettle();
    expect(find.text('모바일 현장 빠른 작업'), findsOneWidget);
    await tester.ensureVisible(find.text('3D 모델 중앙에 집중하중 즉시 배치'));
    await tester.tap(find.text('3D 모델 중앙에 집중하중 즉시 배치'));
    await tester.pumpAndSettle();

    // Tap critical member pill in AppBar to open Mobile Member Inspector Bottom Sheet
    await tester.tap(find.byIcon(Icons.my_location_rounded));
    await tester.pumpAndSettle();
    expect(find.text('원터치 단면 보강 · 개별 변경'), findsOneWidget);
    expect(find.text('단면 1단계 보강'), findsOneWidget);
    await tester.ensureVisible(find.text('단면 1단계 보강'));
    await tester.tap(find.text('단면 1단계 보강'));
    await tester.pumpAndSettle();

    // Dismiss member bottom sheet
    Navigator.of(tester.element(find.text('원터치 단면 보강 · 개별 변경'))).pop();
    await tester.pumpAndSettle();

    // Non-overlapping Mobile Selected Member Dock should be visible
    expect(find.text('상세·보강'), findsOneWidget);

    // Switch bottom navigation tabs
    await tester.tap(find.text('KDS·QA'));
    await tester.pumpAndSettle();
    expect(find.text('BEP QA/QC 검증 게이트 (Gate 1~3)'), findsOneWidget);

    await tester.tap(find.text('내보내기'));
    await tester.pumpAndSettle();
    expect(find.text('파일 저장'), findsOneWidget);
  });
}
