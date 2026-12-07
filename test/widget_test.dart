import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bim_stress_sim/engine/version_manager.dart';
import 'package:bim_stress_sim/main.dart';

void main() {
  testWidgets(
      'Desktop CAE 3-pane layout supports blueprint specs, object threshold dashboard, detail config & version manager',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    expect(
      find.text('BIM StressSim 3D v${AppVersionInfo.currentVersion}'),
      findsOneWidget,
    );
    expect(find.text('BEP QA/QC 검증 게이트 (Gate 1~3)'), findsOneWidget);
    expect(find.text('보강 전/후 대안 비교 (What-if)'), findsOneWidget);
    expect(find.text('코어 전단벽 (2D Q4 Shell) 전단 검토'), findsOneWidget);

    // 1. Click a blueprint linked structural spec chip (250mm slab) & place MRI object
    expect(find.text('1. 건물 도면 불러오기 & 도면 사양 클릭 반영'), findsOneWidget);
    await tester.tap(find.text('250mm'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.textContaining('MRI 의료장비').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('MRI 의료장비').first);
    await tester.pumpAndSettle();

    // Verify real-time threshold proximity dashboard appears immediately
    await tester.ensureVisible(find.text('임계치(100%) 한계'));
    await tester.pumpAndSettle();
    expect(find.textContaining('임계치 근접도 실시간 진단'), findsOneWidget);
    expect(find.text('임계치(100%) 한계'), findsOneWidget);

    // 2. Switch left sidebar to 구조 설정 and verify IFC 4.3 importer button
    await tester.tap(find.text('구조 설정'));
    await tester.pumpAndSettle();
    expect(find.text('IFC 4.3'), findsOneWidget);

    // 3. Open Version & Auto-Update Manager Dialog
    await tester.tap(find.textContaining('v${AppVersionInfo.currentVersion} • 리비전'));
    await tester.pumpAndSettle();
    expect(find.text('버전 관리 · 자동 업데이트'), findsOneWidget);

    await tester.tap(find.text('모델 리비전'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('현재 BIM 모델 리비전 저장'));
    await tester.pumpAndSettle();
    expect(find.textContaining('P02'), findsWidgets);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    // 4. Verify Non-Expert Plain-Language Guide ("비전문가 쉬운 해석") expands cleanly
    expect(find.textContaining('비전문가 쉬운 판정:'), findsOneWidget);
    await tester.tap(find.textContaining('쉬운 비유('));
    await tester.pumpAndSettle();
    expect(find.text('핵심 안전 지표 (일상 비유로 쉽게 보기)'), findsOneWidget);

    // 5. Open Commercial Engineering Lab (Plate FEM / Modal / Envelope / Moving Path)
    await tester.tap(find.text('정밀해석실'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2D Mindlin-Reissner Q4 판요소'), findsOneWidget);
    await tester.tap(find.text('고유치·진동'));
    await tester.pumpAndSettle();
    expect(find.text('바닥 수직 고유진동수'), findsOneWidget);
    await tester.tap(find.text('전조합 포락'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LC1~LC7 전체 조합 일괄 해석 실행'));
    await tester.pumpAndSettle();
    expect(find.textContaining('지배 하중조합:'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Android Mobile navigation bar, object/blueprint tab, quick pills, immersive 3D & member sheet work cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const BimStressSimApp(enableAutoUpdateCheck: false));
    await tester.pumpAndSettle();

    // 5 Bottom navigation bar destinations & prominent version display on Mobile
    expect(find.text('3D 해석뷰'), findsOneWidget);
    expect(find.text('사물·도면'), findsOneWidget);
    expect(find.text('건물·하중'), findsOneWidget);
    expect(find.text('KDS·QA'), findsOneWidget);
    expect(find.text('내보내기'), findsOneWidget);
    expect(find.text('v${AppVersionInfo.currentVersion}'), findsWidgets);
    expect(
      find.textContaining('Build ${AppVersionInfo.buildNumber}'),
      findsWidgets,
    );

    // Mobile Quick View & Load Pill Bar + One-Tap Easy Guide Sheet inside 3D tab
    expect(find.text('검토비'), findsOneWidget);
    expect(find.text('BMD 3D'), findsOneWidget);
    await tester.tap(find.text('쉬운해석'));
    await tester.pumpAndSettle();
    expect(find.textContaining('비전문가 쉬운 구조 해석'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('BMD 3D'));
    await tester.pumpAndSettle();
    expect(find.textContaining('휨모멘트도'), findsWidgets);

    // Toggle Immersive Fullscreen 3D Mode (also shows version) and exit back
    await tester.tap(find.byTooltip('전체화면 3D 집중 보기'));
    await tester.pumpAndSettle();
    expect(find.text('전체화면 종료'), findsOneWidget);
    expect(
      find.text('${AppVersionInfo.appName} v${AppVersionInfo.currentVersion}'),
      findsOneWidget,
    );
    expect(find.text('3D 해석뷰'), findsNothing);
    await tester.tap(find.text('전체화면 종료'));
    await tester.pumpAndSettle();
    expect(find.text('3D 해석뷰'), findsOneWidget);

    // Switch to Mobile '사물·도면' tab and place an object
    await tester.tap(find.text('사물·도면'));
    await tester.pumpAndSettle();
    expect(find.text('1. 건물 도면 불러오기 & 도면 사양 클릭 반영'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('MRI 의료장비').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('MRI 의료장비').first);
    await tester.pumpAndSettle();

    // Tap critical member pill in AppBar to jump to 3D and open Mobile Member Sheet
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.my_location_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('원터치 단면 보강 · 개별 변경'), findsOneWidget);
    await tester.ensureVisible(find.text('단면 1단계 보강'));
    await tester.tap(find.text('단면 1단계 보강'));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.text('원터치 단면 보강 · 개별 변경'))).pop();
    await tester.pumpAndSettle();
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
