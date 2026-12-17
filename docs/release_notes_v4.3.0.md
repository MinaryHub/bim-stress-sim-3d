## BIM StressSim 3D v4.3.0 — Guided Building & Equipment Auto-Fill + Plain-Language Load Explainer

### What's New in v4.3.0 (English)

1. **Building Drawing Auto-Fill & Manual Physical Conditions Editor**
   - Upload or paste `.pdf`, `.dxf`, `.ifc`, `.mgt`, `.bims`, floor-plan images, or structural general notes to auto-fill stories, story height, X/Y spans, material/system grades, slab thickness, column/beam sections, floor design live load, and embedded equipment schedules with visible auto-filled badges.
   - Or manually edit every physical building property directly (stories, bay counts & spans, story height, slab thickness mm, floor live load in `kg/m²` & `kN/m²`, material, and sections).
2. **Custom Equipment Studio & Spec/Schedule Auto-Fill**
   - Add and edit multiple custom objects or equipment items with name, exact weight (`kg`/`ton` switcher), independent `W × D × H` dimensions, XY position, target floor, vibration/moving dynamic impact factor (`1.0×` / `1.25×` / `1.35×`), and 1-tap `★ Best Safe Spot` / `Near Column` / `Floor Center` snaps.
   - Upload or paste equipment spec sheets or multi-item schedules to auto-fill specs or auto-place all equipment cleanly onto floor planes.
3. **Interactive 2D Safe-Zone Heatmap Upgrades**
   - Overlay imported floor-plan blueprint images directly behind the green/amber/red safe-zone heatmap, switch floors inline, tap placed items to select them, inspect canvas name/weight tags, and monitor the live plain-language readout strip (`(X, Y)` coordinates, floor pressure `kg/m²`, nearest column share `%`, and max safe weight `kg`).
4. **6-Step Plain-Language Load Explanation Card (EN/KO)**
   - Every placed item gets an immediate, jargon-free 6-step explanation: car/adult weight analogies, floor contact pressure vs everyday design load (`kg/m²`), tributary beam & corner column load-split percentages (`%`), punching shear water-cup analogy, floor sag check, max allowable weight (`kg`) at that exact spot, and 1-click remedies.

---

### 주요 변경 사항 (한국어)

- **건물 도면 자동 입력 & 물리조건 직접 입력**: `.pdf`, `.dxf`, `.ifc`, `.mgt`, `.bims`, 도면 이미지 및 구조 일반사항(주석·일람표)에서 층수·층고·스팬·재료·슬래브 두께·기둥/보 단면·바닥 설계하중(`kg/m²`) 및 포함된 장비 일람표를 자동 인식하거나, 원하는 건물 조건을 직접 손쉽게 입력·수정할 수 있습니다.
- **내 물건·장비 추가 스튜디오 & 제원표 자동 입력**: 물건·장비의 이름, 무게(`kg`/`ton` 전환), 독립 가로·세로·높이(`W×D×H`), 위치(`X/Y`), 배치 층, 진동/이동 할증계수를 직접 입력하거나 장비 제원표·도면 일람표를 올려 다수 장비를 한 번에 자동 입력·배치할 수 있습니다.
- **2D 안전지도 도면 오버레이 & 다중 선택·실시간 수치 바**: 도면 이미지를 안전지도 배경에 겹쳐 보고, 층 전환·터치/드래그 배치·다중 물건 선택·라벨 확인 및 바닥 압력/최근접 기둥 분담률/이 자리 최대 허용 중량을 즉시 확인할 수 있습니다.
- **6단계 쉬운 하중 계산 설명서 (한/영)**: 승용차/성인 무게 환산, 바닥 누르는 힘(`kg/m²`) 대비 설계기준 비교, 주변 보·모서리 기둥으로 나뉘는 하중 분담률(`%`/`kg`), 바닥 뚫림(물컵 비유), 바닥 처짐 및 안전 허용 한계를 비전문가도 한눈에 이해할 수 있도록 설명합니다.

---

### Platform Binaries Included
- **Windows x64 Official Installer**: `BIM-StressSim-3D-v4.3.0-windows-x64-setup.exe` (Inno Setup 6 + `.bims` file association + `fem_core_rs.dll`)
- **Windows x64 Portable**: `BIM-StressSim-3D-v4.3.0-windows-x64.zip`
- **macOS Universal**: `BIM-StressSim-3D-v4.3.0-macos-universal.zip` (`libfem_core_rs.dylib`)
- **Linux x64**: `BIM-StressSim-3D-v4.3.0-linux-x64.tar.gz` (`libfem_core_rs.so`)
- **Android (`arm64-v8a`)**: `BIM-StressSim-3D-v4.3.0-android.apk` (signed release APK + `libfem_core_rs.so`)
- **Checksums**: `SHA256SUMS.txt`
