# BIM StressSim 3D 실무 수준(Production-Grade) 고도화 개선 방안

> [!IMPORTANT]
> 현재 구현된 **BIM StressSim 3D (MVP v1.0)**는 3D 직접강성법(DSM) 공간 골조 해석, 내부 하중 시뮬레이션, QA/QC Gate 1~3 검증 및 `.mgt` 내보내기까지 크로스플랫폼으로 동작합니다.
> 본 문서는 이를 **실제 건축구조설계사무소·시공사·안전진단 현장에서 신뢰하고 투입할 수 있는 실무 수준**으로 격상하기 위한 핵심 기술 Gap 분석과 단계별 개선 로드맵을 정리합니다.

---

## 1. 현재 MVP vs 실무 수준(Production) 핵심 Gap 분석

| 영역 | 현재 구현 수준 (MVP v1.0) | 실무 요구 수준 (Production) | 실무 투입 중요도 |
| :--- | :--- | :--- | :---: |
| **기하·모델 자유도** | 정형 직교 그리드(균일 스팬·단일 기둥/보 단면) | 가변 경간, 층별 단면 축소, 전이보, 기둥 생략, 캔틸레버, 개구부(E/V·계단실) | ★★★★★ |
| **유한요소(FEM) 정밀도** | 1D Frame(6-DOF) + 2방향 슬래브 근사(Marcus/Gaussian) | 1D Frame + **2D Shell/Plate(MITC4/DKT)** 통합, 전단벽 횡강성, 펀칭전단 | ★★★★★ |
| **구조 기준 검토(Code Check)** | 선형 탄성 총단면 응력비(`(P/A + M/Z) / σ_allow`) | **KDS 41 20 00 RC(철근배근·P-M-M·장기처짐 $I_e$)** 및 **KDS 41 30 00 철골(좌굴·LTB·PMM)** | ★★★★★ |
| **도면·BIM 연동** | 프리셋 기반 + `.mgt` 단방향 텍스트 복사 | **2D DXF/이미지 도면 언더레이**, **`.mgt`/IFC 4.3 양방향 입출력**, midas REST API | ★★★★★ |
| **하중 모델링** | 바닥 등분포(DL/LL) + 점 집중하중 + 체커보드 | 보 위 **선하중(조적/칸막이)**, **부분 면하중(기계실 구역)**, 보 단부 힌지(Pin), 횡하중(지진·풍) | ★★★★☆ |
| **시각화·리포트** | 3D 응력 컨투어·변형도·클릭 인스펙터 | **BMD/SFD/AFD 부재력도 오버레이**, 보강 전/후 비교, **제출용 PDF 구조검토서 자동 생성** | ★★★★☆ |
| **성능·검증 체계** | 단일 스레드 Dart Banded Cholesky (< 1,500 DOF) | `Isolate` 비동기 해석 + **Rust/C++ Sparse 솔버 FFI(10,000+ DOF)** + **midas Gen 교차검증 스위트** | ★★★★☆ |

---

## 2. 영역별 핵심 개선 방안 (구체적 기술 설계)

### 2.1 해석 엔진 및 KDS 41 코드체크 고도화 (`fem_solver.dart`)

1. **비정형·가변 평면 및 개별 부재 속성 지원**
   - `BuildingConfig`의 단일 `spanXM/spanYM/storyHeightM`를 `List<double> spansX, spansY, storyHeights`로 확장하여 실제 도면의 부등경간(예: `6.8m - 8.4m - 6.8m`)과 1층 고층고(필로티·로비 `5.4m`)를 그대로 모델링합니다.
   - **부재별 Override 맵**(`Map<int, MemberOverride>`)을 도입하여 저층부 기둥 단면 확대, 특정 경간 전이보 지정, 2차 보 양단 힌지(`Beam End Release`), 비활성화(기둥 생략/아트리움 개구부)를 지원합니다.
2. **2D Plate/Shell 유한요소 통합 및 전단벽·펀칭전단 해석**
   - 현재의 근사 슬래브 계산 대신 4절점 평판·쉘 요소(**MITC4 / Mindlin-Reissner**)를 전역 강성 행렬에 통합합니다.
   - 코어 전단벽(E/V·계단실) 모델링과 기둥 주위 슬래브 **펀칭전단(2방향 전단, $v_u \le \phi v_c$)** 검토를 추가해 무량판·플랫슬래브 및 중량 장비 하중의 파괴 모드를 정확히 잡아냅니다.
3. **KDS 41 실무 설계 강도 검토 (Elastic → Design Code Check)**
   - **RC (KDS 41 20 00)**: 보/기둥에 철근 배근 정보(상·하부 주근, 띠철근/스터럽)를 입력받아 휨강도($M_u \le \phi M_n$), 전단강도($V_u \le \phi (V_c + V_s)$), 기둥 **3D P-M-M 상관도**를 계산하고, 균열단면 유효관성모멘트($I_e$)와 크리프·건조수축 계수($\lambda_\Delta$)를 반영한 **실제 장기 처짐**을 산출합니다.
   - **Steel (KDS 41 30 00)**: 단면 폭두께비(조밀/비조밀/세장), 비지지 길이($L_b$) 기반 **횡비틀림좌굴(LTB)**, 기둥 유효좌굴길이($KL/r$)를 반영한 **PMM 조합응력비(H1-1a/b)**로 업그레이드합니다.
4. **내부 하중 유형 확장**
   - **선하중(Line Load)**: 조적벽·방화구획 벽체·모노레일 하중을 보 또는 슬래브 위 임의 직선 구간에 배치.
   - **부분 면하중(Patch Load)**: 층 전체가 아닌 특정 구역(전산실·서고·옥상 조경)에만 상이한 활하중/고정하중 적용.
5. **대형 건물용 하이브리드 솔버 아키텍처**
   - UI 프레임 드롭 방지를 위해 해석을 Dart `Isolate`로 분리하고, 대규모(20층+, 10,000+ DOF) 건축물에서는 **Rust `faer` / `nalgebra-sparse` (Sparse LDLT/Cholesky)**를 `dart:ffi`로 연결하여 Windows·Linux·macOS·Android 전 플랫폼에서 수십 ms 내 해석을 완료합니다.

```mermaid
flowchart LR
    UI["Flutter UI (Win/Linux/Mac/Android)"] --> ISO["Dart Isolate (비동기 브리지)"]
    ISO -->|"소·중규모 (< 2,000 DOF)"| DART["Dart Banded FEM 엔진"]
    ISO -->|"대규모 / Shell 포함 (2,000+ DOF)"| FFI["Rust FFI Sparse FEM 솔버 (LDLT/CG)"]
    DART --> CHK["KDS 41 코드체크 (RC PMM / Steel LTB / 펀칭전단)"]
    FFI --> CHK
    CHK --> OUT["3D 컨투어 + BMD/SFD + PDF 보고서 + .mgt"]
```

---

### 2.2 실제 설계도 및 BIM/해석 파일 양방향 연동 (`mgt_exporter.dart` 확장)

실무자가 수동으로 슬라이더를 맞추는 단계를 넘어 **실제 도면과 기존 모델을 즉시 불러오는 파이프라인**이 필수입니다.

1. **2D CAD 도면(DXF) 및 이미지 언더레이(Underlay) 임포트**
   - **DXF 파서**: 구조 평면도 `.dxf`의 레이어(`GRID`, `S-COL`, `S-BEAM`, `S-WALL`)에서 중심선·좌표를 자동 추출해 3D 골조로 변환.
   - **PDF/PNG 도면 트레이싱**: 2D 도면 이미지를 평면 뷰(XY) 배경으로 깔고, 기준 치수선 2점을 찍어 축척(Scale)을 보정한 뒤 클릭으로 기둥·보·장비 하중 위치를 정확히 배치.
2. **midas Gen `.mgt` 양방향 가져오기 (Import + Export)**
   - 현재 Export만 지원하는 [`MidasMgtExporter`](file:///home/antigravity/bim_stress_sim/lib/engine/mgt_exporter.dart#L4-L195)에 **`.mgt` 파서(`MidasMgtImporter`)**를 추가합니다.
   - 구조 엔지니어가 이미 작성한 `.mgt` 파일을 앱(PC 또는 현장 Android 태블릿)에서 열어 즉시 3D 응력 시뮬레이션, 장비 추가 하중 검토(What-if), QA/QC Gate 1~3 검수를 수행할 수 있습니다.
3. **openBIM IFC 4.3 파서 & midas Gen NX REST API 연동**
   - Revit에서 내보낸 `.ifc`(`IfcColumn`, `IfcBeam`, `IfcSlab`, `IfcStructuralCurveMember`)를 직접 임포트.
   - Windows 환경에서는 로컬 midas Gen NX의 REST API와 연동하여 단면/하중 변경안을 midas Gen으로 직접 푸시하고 정밀 해석 결과를 회신받는 하이브리드 워크플로우 구축.

---

### 2.3 3D CAE 뷰포트 및 인터랙션 고도화 (`viewport_3d.dart`)

1. **부재력도(BMD / SFD / AFD) 3D 다이어그램 오버레이**
   - 부재 색상(응력비)뿐 아니라 보·기둥 위에 **휨모멘트도(BMD), 전단력도(SFD), 축력도(AFD)**를 채워진 폴리곤과 최대/최소 수치 콜아웃(`+142.5 kN·m`, `-218.0 kN·m`)으로 직접 표시합니다.
2. **3D 뷰포트 직접 편집(Direct Manipulation)**
   - 뷰포트에서 특정 보/기둥을 우클릭(또는 길게 탭)해 단면 교체, 단부 힌지 설정, 부재 삭제 수행.
   - 평면(XY) 단면 모드에서 슬래브 위 원하는 위치를 클릭/탭해 중량 장비 집중하중이나 부분 면하중 구역을 직관적으로 드래그 배치.
3. **보강 대안 비교 뷰 (Before vs After Split View)**
   - 예: "3층 서버랙 220 kN 추가 시 기존 보 NG(1.18) → `H-600x200` 또는 탄소섬유(CFRP)/강판 보강 후 OK(0.74)"를 좌우 분할 화면 또는 차이값($\Delta\sigma$, $\Delta\delta$, 물량 증가량)으로 즉시 비교합니다.

---

### 2.4 실무 납품 산출물, 프로젝트 관리 및 ISO 19650 협업

1. **프로젝트 영속성 및 OS 네이티브 파일 입출력**
   - `.bims` (JSON 기반 버전 호환 프로젝트 파일) 저장/불러오기, **Undo/Redo 명령 스택**, 최근 작업 목록.
   - 클립보드 복사 외에 Windows/Linux/macOS/Android 네이티브 파일 저장 다이얼로그로 `.mgt`, `.csv`(부재별 응력 전수 테이블), `.json` 직접 저장.
2. **제출용 PDF 구조응력 검토보고서 자동 생성**
   - 발주처·인허가·현장 보고에 바로 첨부할 수 있는 PDF 자동 생성:
     - 표지 및 ISO 19650 문서번호/리비전 메타데이터
     - 건물 제원·재료·단면 일람표 및 KDS 41 하중산정 근거표
     - 3D 응력 컨투어 및 변형도 자동 렌더링 캡처
     - QA/QC Gate 1~3 검수표 및 최위험 부재 상위 10개 상세 수계산 검증식
3. **3D 모델 기반 RFI(도면 질의) 마커**
   - BEP의 도면 불일치 이슈를 3D 뷰포트 내 해당 절점/부재에 핀(Pin)으로 기록하고 상태(`Open / Resolved`)를 프로젝트 파일과 함께 공유.

---

### 2.5 공학적 신뢰성 보증 (midas Gen 벤치마크 회귀 검증)

실무 도구의 생명은 **신뢰성(Verification & Validation)**입니다.

| 검증 항목 | 목표 기준 | 자동화 방법 |
| :--- | :--- | :--- |
| **이론 해(Closed-form) 벤치마크** | 단순보/고정보/캔틸레버/2경간 연속보 처짐·모멘트 오차 **< 0.01%** | `test/benchmarks_test.dart` CI 상시 실행 |
| **midas Gen 교차 검증 (Golden Test)** | 10종 대표 건축물(RC/철골, 편심 집중하중, 체커보드, 전이보)의 주요 부재력·응력·처짐 오차 **< 1.0%** | midas Gen `.out`/CSV 기준값 대비 자동 회귀 테스트 |
| **대규모 스트레스·성능 테스트** | 15층 5×4 경간(약 3,000+ DOF) 해석 시간 **< 300ms** (Desktop) / **< 800ms** (Android) | CI 성능 벤치마크 게이트 |

---

## 3. 추천 단계별 실행 로드맵 (Prioritized Roadmap)

| 단계 | 목표 및 예상 기간 | 핵심 개발 항목 | 완료 시 기대 효과 |
| :--- | :--- | :--- | :--- |
| **Phase 1: 실무 프리체크·현장 툴화** | **2~3주** | • 가변 스팬·층고 및 개별 부재 단면/단부 힌지 편집<br>• **midas Gen `.mgt` 양방향 가져오기(Import)**<br>• **BMD/SFD 부재력도 3D 오버레이**<br>• 프로젝트 저장(`.bims`), 대안 비교(보강 전/후), **PDF 검토보고서 자동 출력** | 기존 midas 모델을 PC/안드로이드에서 열어 내부 장비 하중 변경 검토 및 보고서 작성 즉시 가능 |
| **Phase 2: KDS 41 정밀 설계·도면 연동** | **4~6주** | • **KDS 41 RC(철근·P-M-M·장기처짐) / 철골(좌굴·LTB·PMM) 코드체크**<br>• **2D DXF/이미지 도면 언더레이** 및 슬래브 위 클릭 하중 배치<br>• **2D Plate/Shell(MITC4) 유한요소** 통합 (전단벽·개구부·펀칭전단)<br>• 선하중(벽체) 및 부분 면하중(구역별 활하중) | 2D 설계도만으로 실무 수준의 내부 하중 안전성 판정 및 보강안 정량 도출 가능 |
| **Phase 3: 엔터프라이즈 BIM 통합** | **6~8주+** | • **Rust FFI Sparse FEM 솔버**(10,000+ DOF 고속 해석)<br>• 횡하중(KDS 41 지진·풍하중) 및 P-Delta 2차 효과<br>• **IFC 4.3 파서** & **midas Gen NX REST API** 실시간 연동<br>• midas Gen 10종 벤치마크 검증 스위트 + 스토어/인스톨러 배포(MSIX/DMG/AAB) | 설계사무소·건설사 전사 배포 가능한 상용급 크로스플랫폼 BIM-구조해석 플랫폼 완성 |
