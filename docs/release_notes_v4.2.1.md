## BIM StressSim 3D v4.2.1 — Canvas CJK Font Polish & Updated Documentation Release

### What's New in v4.2.1 (English)

1. **Crisp Cross-Platform Canvas Font Rendering (CJK & Symbols)**
   - Added explicit `Roboto` + CJK fallback font chain (`Noto Sans KR`, `Malgun Gothic`, `Apple SD Gothic Neo`) to global `ThemeData`, 3D viewport glass callouts & load-path labels, 2D floor plan canvas labels, and the KDS 41 `P-M` interaction diagram canvas.
   - Ensures sharp rendering of Korean, English, and engineering symbols across Windows, macOS, Linux, Android, and headless/software renderers.
2. **Refreshed v4.2 Showcase & Store Assets**
   - Updated all 19 Desktop, Android Mobile, and App Store registration screenshots (`screenshots/`) and `README.md` with live v4.2 captures (10-Sec Smart Building Estimator, 2D Safe-Zone Heatmap, 24-Fiber `P-M` Curve, 3D Tributary Load-Path Flow).

---

### 주요 변경 사항 (한국어)

- **3D/2D 캔버스 한글·수식 폰트 렌더링 보강**: 3D 뷰포트 콜아웃·하중경로 라벨, 2D 도면 평면도, KDS 41 `P-M` 상관도 차트 및 전역 테마에 명시적 한글 폰트 폴백(`Noto Sans KR` · `Malgun Gothic` · `Apple SD Gothic Neo`)을 적용하여 Windows·macOS·Linux·Android 전 플랫폼에서 글자가 더욱 선명하게 표시됩니다.
- **최신 v4.2 실행 화면 및 스토어 스크린샷·문서 전면 반영**: 간편 모드 10초 건물 자동 추정기·안전지도, 24-Fiber `P-M` 상관도, 3D 하중 전달 경로 등 최신 UI를 반영한 19종 고해상도 스크린샷 및 `README.md`를 업데이트했습니다.

---

### Platform Binaries Included
- **Windows x64 Official Installer**: `BIM-StressSim-3D-v4.2.1-windows-x64-setup.exe` (Inno Setup 6 + `.bims` file association + `fem_core_rs.dll`)
- **Windows x64 Portable**: `BIM-StressSim-3D-v4.2.1-windows-x64.zip`
- **macOS Universal**: `BIM-StressSim-3D-v4.2.1-macos-universal.zip` (`libfem_core_rs.dylib`)
- **Linux x64**: `BIM-StressSim-3D-v4.2.1-linux-x64.tar.gz` (`libfem_core_rs.so`)
- **Android (`arm64-v8a`)**: `BIM-StressSim-3D-v4.2.1-android.apk` (signed release APK + `libfem_core_rs.so`)
- **Checksums**: `SHA256SUMS.txt`
