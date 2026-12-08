## BIM StressSim 3D v4.1.0 — Easy ⇄ Pro Dual-Mode UX, KDS 41 RSA/Cracked RC/Winkler/V&V, Kreate 3D Bridge & EN/KO Bilingual Release

### What's New in v4.1.0

1. **Easy ⇄ Pro Dual-Mode Workspace (Single Pro FEM Engine, Guided 3-Step Non-Expert UX)**
   - **1-Tap `Easy` / `Pro` Toggle** in both Desktop and Mobile AppBars (persisted automatically in workspace settings).
   - **Interactive 2D Floor Safe-Zone Heatmap**: Visualizes Green (`<80%`), Amber (`80~100%`), and Red (`>100%`) placement zones, column locations, and the optimal safe spot (`★`) with tap/drag equipment placement and instant 2D Map ↔ 3D View switching.
   - **1-Click Auto-Fixer**: Pre-simulates and applies verified Before → After fixes (**Move to Green Zone**, **Auto-Sized Steel Spreader Plate**, **Auto-Upgrade Structure**) with safety score deltas.

2. **Pro-Grade Engineering Fidelity (KDS 41 17 00 & Solver V&V)**
   - **RC Cracked Section Stiffness**: KDS 41 17 00 effective inertia factors (`0.35Ig` beams, `0.70Ig` columns, `0.50J` torsion) toggleable in Structural Config.
   - **Winkler Elastic Soil Spring Foundation (`ks`)**: Supports configurable subgrade modulus (`0~60 MN/m³`) and footing pad area with exact foundation settlement ($\delta_z = R_z / (k_s \cdot A_f)$) and `0.00%` vertical equilibrium error.
   - **KDS 41 17 00 Response Spectrum Analysis (RSA — CQC & SRSS)**: Live Der Kiureghian CQC / SRSS modal combination, 90% modal mass participation check, and `0.85 V_ELF` lower-bound scaling inside Engineering Lab (`Modal·Vibration`).
   - **KDS 41 VE Auto-Design Optimizer & Live 5-Benchmark V&V Suite**: New **`VE·V&V`** tab in Engineering Lab runs non-blocking background Isolates (`Isolate.run`) for minimum-material section optimization (`ratio ≤ 85%`) and 5 closed-form analytical benchmarks (`VV-01`..`VV-05`).

3. **Kreate 3D CAD Bidirectional Live Bridge & glTF 2.0 (`.glb`) Stress Exporter**
   - Auto-discovers running **Kreate** instances (`bridge.json` over local TCP), syncs 3D CAD geometry ↔ structural stress envelopes live, and exports vertex-colored KDS 41 `.glb` stress meshes.

4. **EN / KO Bilingual Localization (English Default)**
   - Full English (default) & Korean UI, reports, analogies, and PDF exports with a 1-tap `EN / 한` language toggle.

5. **Mobile UI Overhaul & Ubiquitous Version Display**
   - Slim vertical 3D tool rail, bottom-sheet Plain-Language Explainer & quick-action FAB grid, and consistent `v4.1.0 (Build 10)` version badges across Mobile and Desktop.

---

### 주요 업데이트 요약 (한국어)
- **Easy ⇄ Pro 듀얼 모드**: 단일 Rust FFI FEM + KDS 41 엔진을 기반으로 비전문가용 3단계 가이드(2D 안전구역 히트맵 · 원클릭 자동 해결사)와 전문가용 3분할 CAE 화면을 상단바 원탭으로 전환합니다.
- **비동기 Isolate 파이프라인 & 전문 공학 기능 확장**: 백그라운드 `Isolate.run` 비동기 해석, RC 균열강성(`0.35Ig/0.70Ig`), Winkler 지반스프링(`ks`) 기초 침하, KDS 41 17 00 응답스펙트럼 동적해석(RSA CQC/SRSS), VE 자동 단면 최적화 및 5종 이론해 V&V 인증 스위트를 제공합니다.
- **Kreate 3D CAD 실시간 양방향 연동**: 실행 중인 Kreate 인스턴스 자동 감지(`bridge.json`) 및 KDS 41 응력 컬러 `.glb` 3D 메쉬 내보내기를 지원합니다.
- **한/영 전환(영어 기본) & 모바일 UI 전면 개선**: 원탭 `EN / 한` 전환, 모바일 세로형 3D 툴 레일, 전 화면 `v4.1.0 (Build 10)` 버전 표시를 적용했습니다.

---

### Verification
- `flutter analyze`: **0 issues**
- `flutter test`: **43 / 43 passed** (including all 5 V&V analytical benchmarks, Rust FFI parity, Kreate live TCP round-trip, and Desktop/Mobile dual-mode widget tests)
