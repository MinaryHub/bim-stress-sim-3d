## BIM StressSim 3D v4.2.0 — Commercial CAE Fidelity & Zero-Jargon Beginner UX Edition

### Highlights (English)

1. **Native Rust Multi-RHS Acceleration (`ABI 420`) & All-Combo Safe-Zone Heatmap**
   - Single-factorization native Rust Banded Cholesky solver (`solve_banded_spd_multi_rhs_f64`) solves batch load cases in `O(m * n * bw)` after factoring stiffness $A = U^T U$ once.
   - Optional full seismic & wind envelope (`LC1~LC7`) integration into the 2D Floor Safe-Zone Heatmap with zero-jank UI frame memoization.
2. **Zero-Jargon Beginner UX (No Blueprint Needed)**
   - **10-Second Smart Building Estimator**: Infers realistic KBC/KDS structural BIM parameters from construction era, building usage, floor area tier, and story count — paired with a **Standard vs. Conservative (-15%) Uncertainty Safety Band**.
   - **Dynamic Impact Factor (`1.0×` Static / `1.25×` Rotating / `1.35×` Forklift)** and **1-Tap Multi-Equipment Arrays** (`4× AI Server Racks`, `Forklift + 2 Pallets`, `2× Heavy Chillers`).
   - **3D Direct Equipment Dragging** on floor planes & **3D Animated Tributary Load-Path Flow** (`Object -> 4 Floor Beams -> 4 Corner Columns -> Foundations`).
3. **Commercial CAE KDS 41 Engineering Fidelity**
   - **24-Fiber Strain-Compatibility RC Column P-M-M Interaction**, **KDS 41 30 20 Encased SRC Composite Column/Beam Design**, and **KDS 41 20 00 Eccentric Two-Way Punching Shear** with unbalanced moment transfer ($\gamma_v M_u c / J_c$).
   - **RC Monolithic Slab T-Beam Effective Flange**, **Beam-Column Joint Rigid End Zone**, and **Floor In-Plane Rigid Diaphragm Coupling** (`0.00%` static equilibrium error).
   - Interactive **P-M Interaction Curve · Continuous `x/L` Internal Force Probe · Traceable KDS 41 Calculation Sheet** inspector dialog.
4. **1-Click Structural Engineer Review Package (`.zip`)**
   - Exports 5 industry-standard deliverables in a single `.zip`: `01_Executive_Safety_Report_A4.pdf`, `02_KDS41_Detailed_Calculation_Sheet.md`, `03_Midas_Gen_Model.mgt`, `04_OpenBIM_Model_IFC4x3.ifc`, and `05_BIM_StressSim_Project.bims.json`.

---

### 주요 변경 사항 (한국어)

- **Rust 네이티브 다중 하중(`Multi-RHS`, `ABI 420`) 고속 해석 & 전 조합(`LC1~LC7`) 안전지도**: 강성행렬 단일 분해 기반 다중 하중벡터 고속 풀이 및 지진·풍하중 전체 조합을 반영한 바닥 안전 배치 지도 지원
- **도면 없이 쓰는 10초 건물 자동 추정기 & 불확실성 안전범위**: 준공연도·용도·면적·층수만으로 KBC/KDS 구조 모델을 역산하고 **표준 추정 점수 ↔ 보수적 하한(-15%) 안전범위**를 함께 제시
- **동적 충격계수(`1.0×` / `1.25×` / `1.35×`) · 다중 장비 군집 배치 · 3D 직접 드래그 & 하중 전달 경로 애니메이션**: 3D 뷰포트에서 장비를 직접 끌어 옮기고 주변 보·기둥 분담률(%) 흐름을 실시간 확인
- **상용급 KDS 41 정밀 해석**: 24-Fiber 변형률 적합 RC 기둥 `P-M-M`, `KDS 41 30 20` 매입형 `SRC` 합성구조, 불균형 모멘트 전달 편심 펀칭전단, T형보 유효폭·패널존 강역·층별 면내 강막(`Rigid Diaphragm`), 대화형 `P-M` 상관도·연속 `x/L` 내력 스캐너·추적형 구조계산서 탑재
- **원클릭 구조기술사 검토 패키지(`.zip`) 발급**: A4 요약 PDF + 상세 KDS 41 구조계산서(`.md`) + midas Gen(`.mgt`) + OpenBIM `IFC4X3`(`.ifc`) + 원본 프로젝트(`.bims.json`) 5종 일괄 패키징

---

### Platform Binaries Included
- **Windows x64 Official Installer**: `BIM-StressSim-3D-v4.2.0-windows-x64-setup.exe` (Inno Setup 6 + `.bims` file association + `fem_core_rs.dll`)
- **Windows x64 Portable**: `BIM-StressSim-3D-v4.2.0-windows-x64.zip`
- **macOS Universal**: `BIM-StressSim-3D-v4.2.0-macos-universal.zip` (`libfem_core_rs.dylib`)
- **Linux x64**: `BIM-StressSim-3D-v4.2.0-linux-x64.tar.gz` (`libfem_core_rs.so`)
- **Android (`arm64-v8a`)**: `BIM-StressSim-3D-v4.2.0-android.apk` (signed release APK + `libfem_core_rs.so`)
- **Checksums**: `SHA256SUMS.txt`
