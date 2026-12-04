<p align="center">
  <img src="assets/icon/app_icon.png" alt="BIM StressSim 3D Icon" width="120" />
</p>

# BIM StressSim 3D v4.1 — 엔터프라이즈 건축 구조 응력 시뮬레이터

**Windows · Linux · macOS · Android · Web** 단일 코드베이스(Flutter + Rust FFI) 엔터프라이즈 크로스플랫폼 3D 건축 구조 해석 및 BIM 연동 플랫폼입니다.

## 스크린샷 (Screenshots)

| 데스크톱 3D 응력 컨투어 & KDS 41 검토 | 버전 관리 · GitHub 자동 업데이트 |
| :---: | :---: |
| ![Desktop 3D Stress Contour](screenshots/01_desktop_3d_stress_contour.png) | ![Version & Auto-Update Manager](screenshots/02_version_autoupdate_manager.png) |

| 철골 H형강 프리셋 & KDS 41 30 00 LTB 검토 | Android 모바일 3D 뷰포트 (퀵 바 · FAB · 배지) |
| :---: | :---: |
| ![Steel KDS 41 Inspector](screenshots/03_desktop_steel_kds41_inspector.png) | ![Android Mobile 3D View](screenshots/04_android_mobile_3d_view.png) |

| 모바일 부재 상세검토 & 원터치 단면 보강 시트 | 모바일 현장 빠른 작업 시트 (프리셋 · 하중 · RFI) |
| :---: | :---: |
| ![Android Mobile Member Sheet](screenshots/05_android_mobile_member_sheet.png) | ![Android Mobile Quick Field Sheet](screenshots/06_android_mobile_quick_field_sheet.png) |

| 특정 층 사물(중량·사이즈) 배치 & CAD 2D 평면도 | 정밀 3D X-Ray 투시 모드 (내부 사물 · `b0` 펀칭 링) |
| :---: | :---: |
| ![Object Placement & Threshold Proximity](screenshots/07_object_placement_threshold_desktop.png) | ![Desktop X-Ray Mode](screenshots/08_desktop_xray_mode.png) |

## v4.1.0 신규 기능 — UX & Performance Update ([릴리스 노트](docs/release_notes_v4.1.0.md))

- **Material 3 디자인 시스템 & 라이트/다크/시스템 테마** (`lib/theme/app_theme.dart`)
  - 통합 색상·간격 토큰, 컴포넌트 테마 일괄 적용, `Ctrl+Shift+L` 테마 전환(워크스페이스 자동 저장)
- **백그라운드 FEM 해석** (`lib/engine/analysis_pipeline.dart`)
  - 골조 FEM·판요소·진동·임계치·쉬운 해석을 `compute()` Isolate에서 실행하고 요청을 병합(마지막 입력 우선) 처리, 실패 시 마지막 정상 모델로 자동 복구
  - LC1~LC7 포락 및 장비 이동경로도 백그라운드에서 실행
- **3D 뷰포트 성능·시각화** (`lib/widgets/viewport_3d.dart`)
  - 카메라 전용 리페인트(드래그 중 위젯 재빌드 없음), Paint/TextPainter 캐시, `drawVertices` 구로 셰이딩 슬래브 히트맵
  - 눈금형 컬러 범례(0.8 주의선·최대값 마커), 호버 툴팁·선택 글로우, 우클릭/Shift 드래그 화면 이동, 키보드 카메라 조작(`R`, `1`~`4`, `+`/`-`, 방향키)
- **반응형 워크스페이스** (`lib/screens/simulator_home.dart`)
  - 데스크톱 접이식 좌/우 패널(`Ctrl+B` / `Ctrl+Alt+B`)과 하단 상태 표시줄, 태블릿 결과 드로어, 모바일 360px 대응
  - Undo/Redo 50단계, `F1` 단축키 도움말, 해석 중 진행 표시
- **안정성**: 잘못된 프로젝트 JSON 방어, Rust 결과 NaN 시 Dart 솔버 자동 대체, 다이얼로그 컨트롤러 dispose 시점 오류 및 레이아웃 오버플로 수정

## 정밀 3D/2D 구조 시각화 엔진 (`정밀 3D` · `X-Ray 투시` · `해석선`)

- **방향성 3D 볼류메트릭 솔리드 렌더링** (`lib/widgets/viewport_3d.dart`)
  - 실제 단면 치수를 반영한 3D 기둥·다구간 응력 그라데이션 보(휨/전단 포락선 따라 색상 연속 변화), 지반 3D 콘크리트 기초 패드 + 앰비언트 그림자, 층고 데이텀(`1F`~`RF +20.7m`) 및 스팬 치수 표시
- **고해상도 8×8 슬래브 컨투어 & 등응력선(Iso-Stress Contours)** (`lib/widgets/viewport_3d.dart`, `lib/widgets/object_blueprint_panel.dart`)
  - 이중선형 보간(Bilinear Interpolation) + Marching Squares **등응력선(35%·55%·75%·95%)** 및 3D 슬래브 두께 스커트
- **장비 3D 섀시 + KDS 41 `b0` 펀칭전단 임계 둘레 링 & CAD급 2D 배치도**
  - 배치 사물 하부 강재 베이스·상부 패널 디테일·점선 `b0` 펀칭전단 임계 둘레·전면부 각도형 콜아웃 지시선 및 2D 평면도 등응력선/해치/치수선 연동

## 특정 층 사물(중량·사이즈) 배치 & 도면 사양 클릭 반영

- **건물 도면 불러오기 & 도면 연계 구조 사양 원클릭 반영** (`lib/widgets/object_blueprint_panel.dart`, `lib/engine/file_loader_io.dart`)
  - 실제 `.dxf` / `.ifc` / `.mgt` / `.bims` 및 도면 이미지(`.png`/`.jpg`) 불러오기 지원
  - 실무 구조도면 템플릿 4종(`S-101` 업무시설 RC, `S-201` 지식산업센터 공장동, `S-301` 상가 리모델링, `S-401` 철골 물류동) 및 **도면 일람표 사양 태그(재료 강도, 슬래브 두께, 주보/기둥 규격, 설계활하중, 층수·스팬) 클릭 즉시 반영**
- **특정 층 3D 사물 배치 (중량 · 사이즈 · 2D 평면 드래그)** (`lib/models/object_placement_models.dart`, `lib/widgets/viewport_3d.dart`)
  - MRI(4.5t)·AI 서버랙(1.8t)·CNC/프레스(8t)·대형 수조(12t)·ESS/금고(3.2t)·냉동기(6.5t) 원클릭 배치 및 중량(`kg`/`t`/`kN`), 가로×세로×높이(`m`), 접지 면압(`kN/m²`·`kg/m²`) 실시간 계산
  - 2D 도면 평면 배치도에서 탭·드래그로 위치 이동 시 3D 뷰포트의 반투명 사물 박스 및 3×3 접지하중 FEM 해석이 즉시 연동
- **KDS 41 임계치 근접도(%) & 한계 중량 역산 대시보드** (`lib/engine/object_placement_analyzer.dart`)
  - 4대 구조 임계치(접지 둘레 $b_0$ 기반 **슬래브 펀칭전단**, **슬래브 국부 휨·면압**, **지지 보 KDS 41**, **지지 기둥 PMM**)의 배치 전→후 변화 및 임계치(100%) 근접률·잔여 여유율(%) 표시
  - 현재 층·위치·사이즈 기준 **임계치(100%) 도달 한계 중량(kg)** 및 **추가 적재 가능 여유 중량** 실시간 역산, `기둥 인접부 이동`·`하중분산판(+0.6m)` 원터치 최적화 지원

## 모바일 UI 전용 기능 (Android / 모바일 웹)

- **3D 퀵 뷰 & 하중 필 바** (`lib/widgets/viewport_3d.dart`)
  - 3D 화면을 벗어나지 않고 `검토비` · `BMD 3D` · `SFD 3D` · `처짐` · `지진 Ex` · `변형` · `슬래브` · `하중표시` 원터치 전환
- **전체화면 3D 집중 보기 & 향상된 터치 제스처** (`lib/widgets/viewport_3d.dart`, `lib/widgets/mobile_sheets.dart`)
  - AppBar/HUD/하단바를 숨기는 전체화면 3D 모드, 더블 탭 카메라 리셋, 확대된 모바일 부재 터치 반경(26px), 햅틱 피드백, 터치 제스처 가이드 시트
- **부재 상세검토 & 원터치 단면 보강 바텀시트** (`lib/widgets/mobile_sheets.dart`)
  - KDS 41 휨/전단/PMM 실시간 진행률 바, `단면 1단계 보강`/`축소` 즉시 반영, 양단 힌지 토글, 3D RFI 핀 바로 등록 및 비겹침 선택 부재 미니 도크
- **모바일 현장 빠른 작업 FAB & 실시간 배지 네비게이션** (`lib/screens/simulator_home.dart`)
  - 프리셋 카드 캐러셀, LC1~LC7 하중조합 전환, 내부 장비 집중하중/3D RFI 핀 즉시 배치, 기준안·리비전 스냅샷 저장 및 하단 탭 실시간 경고/하중 배지

## v3.1.0 신규 기능

- **GitHub Releases 기반 자동 업데이트** (`lib/engine/auto_updater.dart`, `lib/engine/auto_updater_io.dart`)
  - 앱 실행 시 비동기 백그라운드 최신 버전 확인 (`knoxxr/bim-stress-sim-3d` GitHub Releases API)
  - 현재 OS(Windows `.zip` / macOS `.zip` / Linux `.tar.gz` / Android `.apk`) 전용 패키지 자동 매칭 및 실시간 진행률 스트리밍 다운로드
  - 다운로드 폴더 및 릴리스 페이지 원클릭 열기 지원
- **앱 버전 관리 & ISO 19650 프로젝트 모델 리비전 관리** (`lib/engine/version_manager.dart`, `lib/widgets/version_update_dialog.dart`)
  - SemVer 비교·릴리스 변경 이력(`v1.0.0` ~ `v3.1.0`) 내장 뷰어
  - ISO 19650 CDE 워크플로우 상태 관리 (`WIP S0` → `Shared S3` → `Published A1`), 리비전 코드 자동 증분(`P01` → `P02` / 공식 발행 `C01`), 스냅샷 원클릭 복원 및 표준 파일명 자동 생성
- **크로스플랫폼 전용 앱 아이콘 적용** (`assets/icon/app_icon.png`)
  - Windows(`.ico`), macOS(`.appiconset` 스쿼클), Linux(GTK 창 아이콘), Android(`mipmap-*`), Web(`favicon`/`PWA`) 및 인앱 UI 전체 반영

## 핵심 구조 해석 & BIM 연동 기능 (v3.0+)

- **Rust 네이티브 FFI 고속 FEM 솔버** (`native/fem_core_rs/`, `lib/engine/rust_ffi_solver.dart`)
  - 순수 Rust(`-O3`, LTO) Banded Cholesky SPD 및 Sparse CSR PCG 선형 솔버 (`cdylib`: `.so` / `.dll` / `.dylib`)
  - Dart FFI 동적 로딩 + Web/미지원 환경 자동 순수 Dart 폴백
- **2D Q4 Shell 코어 전단벽 + KDS 41 횡하중 + P-Delta 2차 효과** (`lib/engine/fem_solver.dart`)
  - 2×2 가우스 적분 **4절점 Q4 평면응력 쉘 코어 전단벽** 유한요소 전역 강성 행렬 통합 및 KDS 41 20 00 벽체 전단검토
  - **KDS 41 17 00 등가정적 지진하중(Ex/Ey)** & **KDS 41 12 00 설계풍하중(Wx)** 자동 산정 및 수평 평형 검산
  - **반복 P-Delta 2차 기하강성($K_G$)** 반영, 층간변위각($\Delta/h \le 0.015$) 및 안정계수($\theta$) 차트
- **KDS 41 설계강도 코드체크 + 3D BMD/SFD + 비정형 모델링** (`lib/engine/code_checker.dart`, `lib/widgets/viewport_3d.dart`)
  - RC(Whitney 휨·전단·P-M-M 기둥·Branson $I_e$ 장기처짐·펀칭전단) / 철골(좌굴·LTB·H1-1 PMM)
  - 3D 휨모멘트도(BMD)·전단력도(SFD)·코어 전단벽·횡하중 화살표·**ISO 19650 3D RFI 질의 핀** 시각화
  - 보강 전/후 대안 비교(Baseline Snapshot) + Undo/Redo
- **실무 양방향 BIM·CAE 입출력**
  - **openBIM IFC 4.3 STEP 파서** (`lib/engine/ifc_importer.dart`)
  - **2D CAD `.dxf` 그리드 파서** (`lib/engine/dxf_importer.dart`)
  - **midas Gen `.mgt` 양방향 입출력** + **midas Gen NX REST API(`MAPI-Key`) 실시간 푸시 클라이언트** (`lib/engine/midas_api_client.dart`)
  - 제출용 인쇄/PDF 검토서(`.html`), 부재 응력표(`.csv`), 프로젝트 파일(`.bims`) OS 네이티브 파일 저장

## 빌드 및 검증

```bash
# 1. Rust 네이티브 FFI 솔버 테스트 및 빌드
cd native/fem_core_rs && cargo test && cargo build --release && cd ../..

# 2. Flutter 정적 분석 및 전체 41개 검증 테스트
flutter analyze && flutter test

# 3. Linux 릴리스 빌드 (+ Rust FFI .so 번들링)
flutter build linux --release
cp native/fem_core_rs/target/release/libfem_core_rs.so build/linux/x64/release/bundle/lib/

# 4. Android 릴리스 APK 빌드
flutter build apk --release
```
