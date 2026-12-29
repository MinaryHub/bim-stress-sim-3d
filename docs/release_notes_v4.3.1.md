## BIM StressSim 3D v4.3.1 — Minimal Dark-Slate UI Redesign & Zero-Overlap 3D HUD

### What's New in v4.3.1 (English)

1. **Unified Minimal Dark-Slate Design System (`UiTokens`)**
   - Introduced cohesive matte dark-slate surfaces (`#080C14` / `#0C121E` / `#121929` / `#172033`), crisp 1px hairline borders, calm typography hierarchy, and semantic-only color accents wired globally into Material 3 `ThemeData`.
2. **Zero-Overlap Desktop 3D Viewport HUD**
   - Fixed the Desktop top-left KPI badge and top-right camera toolbar collision using a responsive `LayoutBuilder` breakpoint (`>= 860px` side-by-side / `< 860px` clean 2-row separation) with streamlined metrics (`Status · KDS · Defl · ms`) and flexible status text truncation.
   - Unified floating HUD surfaces (legend, hint, member inspector, mobile quick pills & rail) with translucent minimal glass styling.
3. **Cleaner AppBar & Focused Easy Mode Chrome**
   - Replaced neon-bordered passive AppBar buttons with quiet ghost/subtle pills separated by subtle vertical hairlines, and hid Pro-only controls (`SI`, `Easy Guide ON`, `Critical:`) on Desktop when focused in Easy Mode.
4. **Simplified Guided Flow & Pro Panels**
   - Replaced the heavy gradient Easy Mode header banner with a sleek 1-line 3-step stepper (`1 Building › 2 Place › 3 Explain & Fix`), removed duplicate score pills, and redesigned `EasyLoadExplanationCard` and Step 3 Auto-Fix rows without double-nested borders.
   - Compacted the Pro `ObjectBlueprintPanel` structural drawing templates into a sleek horizontal scroll strip and unified card styling across `ResultsPanel`, `ConfigPanel`, and `PlainLanguageGuidePanel`.

---

### 주요 변경 사항 (한국어)

- **통일된 미니멀 다크 슬레이트 디자인 시스템 (`UiTokens`)**: 차분한 매트 다크 표면(`#080C14` / `#0C121E` / `#121929` / `#172033`), 1px 헤어라인 보더, 정돈된 타이포그래피 위계와 시맨틱 강조색을 전역 Material 3 테마에 일괄 적용했습니다.
- **데스크톱 3D 뷰포트 상단 HUD 겹침/오버플로 해결**: 반응형 `LayoutBuilder` 분기(`>= 860px` 좌우 나란히 / `< 860px` 2단 분리)와 간결한 KPI 지표(`상태 · KDS · 처짐 · ms`), `Flexible` 말줄임 처리로 모든 화면 폭에서 겹침 없이 표시됩니다.
- **상단 AppBar 및 간편 모드 집중 화면 개선**: 과한 네온 테두리 버튼을 차분한 고스트/서브틀 버튼과 수직 헤어라인 구분선으로 정리하고, 간편 모드에서는 데스크톱 전문가 전용 컨트롤(`SI`, `Easy Guide ON`, `Critical:`)을 숨겨 흐름에 집중하도록 단순화했습니다.
- **쉬운 설명서 & 전문가 패널 시각 계층 단순화**: 간편 모드 상단 그라데이션 배너를 1줄 3단계 스텝퍼(`1 건물 › 2 배치 › 3 설명·해결`)로 바꾸고, `EasyLoadExplanationCard`와 원클릭 자동 해결사의 이중 테두리를 제거했으며, 전문가 패널의 도면 템플릿 카드를 가로 스크롤 스트립으로 컴팩트하게 압축했습니다.

---

### Platform Binaries Included
- **Windows x64 Official Installer**: `BIM-StressSim-3D-v4.3.1-windows-x64-setup.exe` (Inno Setup 6 + `.bims` file association + `fem_core_rs.dll`)
- **Windows x64 Portable**: `BIM-StressSim-3D-v4.3.1-windows-x64.zip`
- **macOS Universal**: `BIM-StressSim-3D-v4.3.1-macos-universal.zip` (`libfem_core_rs.dylib`)
- **Linux x64**: `BIM-StressSim-3D-v4.3.1-linux-x64.tar.gz` (`libfem_core_rs.so`)
- **Android (`arm64-v8a`)**: `BIM-StressSim-3D-v4.3.1-android.apk` (signed release APK + `libfem_core_rs.so`)
- **Checksums**: `SHA256SUMS.txt`
