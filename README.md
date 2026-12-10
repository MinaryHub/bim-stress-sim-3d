<p align="center">
  <img src="assets/icon/app_icon.png" alt="BIM StressSim 3D Icon" width="110" />
</p>

# BIM StressSim 3D v4.2.0 — 상용급 3D 건축 구조 응력 시뮬레이터 & 비전문가 간편 안전진단 플랫폼

**Windows (`.exe` Installer & `.zip`) · macOS · Linux · Android · Web** 단일 코드베이스(**Flutter + Native Rust FFI ABI 420**) 크로스플랫폼 3D 건축 구조 해석, 중량 장비 배치 안전진단 및 OpenBIM 협업 플랫폼입니다.

<p align="center">
  <img src="screenshots/store_feature_graphic_1024x500.png" alt="BIM StressSim 3D v4.2.0 Feature Graphic" width="900" />
</p>

---

## 최신 실행 화면 스크린샷 (`v4.2.0` Live Captures)

| 도면 없이 10초 건물 추정 & 바닥 안전지도 (`Easy Mode`) | 24-Fiber KDS 41 `P-M` 상관도 & 내력 스캐너 |
| :---: | :---: |
| ![Easy Mode Safe-Zone & Smart Estimator](screenshots/09_easy_mode_safe_zone_estimator.png) | ![24-Fiber P-M Interaction & Force Probe](screenshots/10_fiber_pmm_and_force_probe.png) |

| 데스크톱 3-Pane 3D 응력 컨투어 & KDS 41 검토 | 특정 층 사물 배치 · 3D 하중 전달 경로 & 임계치 진단 |
| :---: | :---: |
| ![Desktop 3D Stress Contour](screenshots/01_desktop_3d_stress_contour.png) | ![Object Placement & 3D Load-Path Flow](screenshots/07_object_placement_threshold_desktop.png) |

| 정밀 3D X-Ray 투시 모드 (내부 사물 · `b0` 링 · 하중경로) | 철골 H형강 프리셋 & KDS 41 30 00 LTB 검토 |
| :---: | :---: |
| ![Desktop X-Ray Mode](screenshots/08_desktop_xray_mode.png) | ![Steel KDS 41 Inspector](screenshots/03_desktop_steel_kds41_inspector.png) |

| 버전 관리 · GitHub 자동 업데이트 (`v4.2.0`) | Android 모바일 3D 뷰포트 (하중 전달 경로 · 빠른 분석) |
| :---: | :---: |
| ![Version & Auto-Update Manager](screenshots/02_version_autoupdate_manager.png) | ![Android Mobile 3D View](screenshots/04_android_mobile_3d_view.png) |

| 모바일 부재 상세검토 & 원터치 단면 보강 시트 | 모바일 현장 빠른 작업 시트 (프리셋 · 하중 · Kreate) |
| :---: | :---: |
| ![Android Mobile Member Sheet](screenshots/05_android_mobile_member_sheet.png) | ![Android Mobile Quick Field Sheet](screenshots/06_android_mobile_quick_field_sheet.png) |

### 앱 스토어 등록용 쇼케이스 (`screenshots/store_*`)

| 모바일 3D 구조해석 & 하중경로 | 비전문가 쉬운 구조 해석 가이드 | 중량 사물 배치 · 동적 충격계수 |
| :---: | :---: | :---: |
| ![Store Mobile 3D](screenshots/store_01_mobile_3d_overview.png) | ![Store Easy Guide](screenshots/store_02_mobile_easy_guide.png) | ![Store Object Placement](screenshots/store_03_mobile_object_placement.png) |

| 데스크톱 3-Pane 상용 스위트 (`16:9`) | 도면 없이 10초 건물 추정 & 안전지도 (`16:9`) |
| :---: | :---: |
| ![Store Desktop Suite](screenshots/store_06_desktop_commercial_suite.png) | ![Store Desktop Easy Safe-Zone](screenshots/store_08_desktop_easy_safe_zone.png) |

---

## v4.2.0 핵심 신규 기능 (전문가급 CAE 정밀도 × 초보자 무지식 UX)

### 1. 도면이 없어도 10초 만에 진단하는 비전문가 간편 모드 (`Easy Guided Mode`)
- **10초 건물 자동 추정기 & 불확실성 안전범위 (`lib/engine/smart_building_estimator.dart`)**
  - 준공연도(`2004년 이전` / `2005~2015 KBC` / `2016+ KDS 41`), 건물 용도, 바닥 면적 규모, 지상 층수만 고르면 해당 시기 한국 건축구조기준(KBC/KDS)에 부합하는 기둥·보·슬래브·철근비를 자동 역산합니다.
  - 도면 미확인 리스크를 방지하기 위해 **표준 추정 점수 ↔ 보수적 하한(-15% 노후·단면 축소) 안전범위**를 동시에 산출합니다.
- **2D 바닥 안전 배치 히트맵 (초록/노랑/빨강) & 다중 장비 군집 프리셋 (`lib/widgets/easy_mode_workspace.dart`)**
  - 바닥 어디에 장비를 놓아야 안전한지 격자별 KDS 41 검토비로 시각화하며, 지진·풍하중 전체 조합(`LC1~LC7`) 포락 반영 토글을 지원합니다.
  - **동적 충격·진동 할증계수**(`정적 1.0×` / `회전·진동 1.25×` / `지게차 주행 1.35×`) 및 **다중 장비 군집 배치**(`AI 서버랙 4열`, `지게차+팔레트 2열`, `대형 냉동기 2대 병렬`)를 원탭으로 시험할 수 있습니다.
- **3D 장비 직접 드래그 & 3D 하중 전달 경로(Load-Path) 애니메이션 (`lib/widgets/viewport_3d.dart`)**
  - 3D 뷰포트 바닥면 위에서 장비를 마우스·터치로 직접 드래그 이동하면 즉시 재해석되며, **장비 → 주변 4개 보 → 4개 모서리 기둥 → 기초**로 전달되는 하중 분담률(%)과 흐름 화살표를 실시간 애니메이션으로 보여줍니다.

### 2. 상용 엔지니어링 솔버 수준의 KDS 41 정밀 해석 (`Step C`)
- **24-Fiber 변형률 적합 RC 기둥 `P-M-M` & `KDS 41 30 20` 매입형 `SRC` 합성구조 (`lib/engine/fiber_pmm_and_src_checker.dart`)**
  - 24층 콘크리트 섬유 + 4단 철근 레이어 변형률 적합(`ε_cu = 0.003`) 적분으로 RC 기둥 이축 `P-M-M` 상관곡선과 강도감소계수 `φ(ε_t)`를 정밀 산정합니다.
  - 지식산업센터·중공업 건물용 **매입형 철골철근콘크리트(`SRC`, `KDS 41 30 20`)** 합성기둥·합성보 설계 검토를 지원합니다.
- **불균형 모멘트 전달 2방향 편심 펀칭전단 (`KDS 41 20 00`)**
  - 직접 전단응력뿐 아니라 편심 하중에 의한 불균형 모멘트 전달 계수 $\gamma_v$ 및 위험단면 극관성모멘트 $J_c$($v_{u,\max} = V_u/(b_0 d) + \gamma_v M_u c / J_c$)를 반영합니다.
- **일체화 T형보 유효폭 · 보-기둥 패널존 강역 · 층별 면내 강막(`Rigid Diaphragm`) (`lib/engine/fem_solver.dart`)**
  - 슬래브 일체화 RC T형보 유효플랜지 강성, 접합부 강역(`rigidZoneFactor`), 층별 면내 강막 구속(`enableRigidDiaphragm`), 균열단면 유효강성(`0.35Ig`/`0.70Ig`), Winkler 탄성 지반스프링(`ks`), 2D Mindlin-Reissner Q4 판요소 개구부 해석, 고유치 진동(AISC DG11) 및 응답스펙트럼(`RSA CQC/SRSS`) 해석을 모두 지원합니다 (`0.000%` 정적 평형 오차 유지).
- **대화형 `P-M` 상관도 · 연속 `x/L` 내력 스캐너 · 수식 추적형 계산서 (`lib/widgets/member_pmm_and_probe_dialog.dart`)**
  - 부재별 공칭 `(Mn, Pn)` 및 설계 `(φMn, φPn)` 상관곡선 위의 현재 하중점 `(Mu, Pu)` 확인, `0 ≤ x/L ≤ 1` 연속 모멘트·전단력·처짐 스캐닝, KDS 41 조항·수식이 기록된 마크다운 상세 구조계산서 원클릭 복사를 제공합니다.

### 3. 네이티브 Rust Multi-RHS 고속 해석 (`ABI 420`) & 원클릭 구조기술사 패키지 (`.zip`)
- **단일 Cholesky 분해 Multi-RHS Rust FFI 솔버 (`native/fem_core_rs/src/lib.rs`)**
  - 강성행렬 $A = U^T U$를 1회만 분해한 뒤 다중 하중조합·격자 하중벡터를 `O(m * n * bw)` 전방/후방 대입으로 초고속 일괄 계산합니다.
- **원클릭 구조기술사 검토 패키지 (`.zip`, `lib/engine/engineer_handoff_packager.dart`)**
  - 비전문가가 1차 검토한 모델을 건축구조기술사에게 바로 전달할 수 있도록 5종 표준 산출물을 단일 `.zip`으로 묶어 발급합니다:
    1. `01_Executive_Safety_Report_A4.pdf` (A4 2페이지 시각 요약 안전진단 보고서)
    2. `02_KDS41_Detailed_Calculation_Sheet.md` (수식 추적형 KDS 41 상세 구조계산서)
    3. `03_Midas_Gen_Model.mgt` (midas Gen 직접 입력 스크립트)
    4. `04_OpenBIM_Model_IFC4x3.ifc` (Revit / Tekla / IFC 뷰어용 OpenBIM `IFC4X3` 모델)
    5. `05_BIM_StressSim_Project.bims.json` (무손실 원본 프로젝트 파일)
- **Kreate 3D CAD 실시간 양방향 브리지 & `.glb` 3D 응력 메쉬 내보내기 (`lib/engine/kreate_bridge_service.dart`, `lib/engine/glb_stress_exporter.dart`)**
- **한/영 실시간 전환 (`English` 기본 ↔ `한국어`) & 공식 Windows x64 설치 파일 (`BIM-StressSim-3D-v4.2.0-windows-x64-setup.exe`)**

---

## 빌드 및 검증

```bash
# 1. Rust 네이티브 FFI 솔버(ABI 420) 단위 테스트 및 릴리즈 빌드
cargo test --manifest-path native/fem_core_rs/Cargo.toml
cargo build --release --manifest-path native/fem_core_rs/Cargo.toml

# 2. Flutter 정적 분석(이슈 0건) 및 전체 53개 통합 검증 테스트
flutter analyze && flutter test

# 3. Linux x64 릴리즈 빌드 (+ Rust FFI .so 번들링)
flutter build linux --release
cp native/fem_core_rs/target/release/libfem_core_rs.so build/linux/x64/release/bundle/lib/

# 4. Android arm64-v8a 릴리즈 APK 빌드
flutter build apk --release
```
