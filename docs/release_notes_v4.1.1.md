## BIM StressSim 3D v4.1.1 — Prominent Analyze / Deep Lab Controls & Live Auto-Solved Status Bar

### What's New in v4.1.1

1. **Always-Visible `Auto-Solved ✓ (ms)` Status Strip + `Analyze` / `Lab` Buttons**
   - Added a live analysis status strip at the top of the **Desktop/Tablet left sidebar** and **Mobile `Objects` & `Model` tabs**, clearly showing real-time FEM auto-solve status (`Auto-Solved ✓ X.X ms`), safety score, max code ratio, and 1-tap **`Analyze`** and **`Lab`** buttons.
   - Tapping **`Analyze`** executes an immediate re-solve with haptic feedback and a floating summary banner (`Analysis complete • Safety Score • Max Ratio`) with a direct **`Deep Lab`** action link.

2. **Clear Labeled `Analyze` (`분석`) Pill in Mobile AppBar**
   - Replaced the unlabeled flask icon on Mobile with a bright cyan labeled **`▶ Analyze`** (**`▶ 분석`**) button and compacted mobile AppBar spacing so 412px smartphones display every control cleanly with zero overflow.

3. **Easy Mode Live Status & Deep Analysis Shortcuts**
   - Added **`Auto-Solved`** timing badge, **`Analyze` (`분석 실행`)**, and **`Deep Lab` (`정밀해석`)** buttons directly in Easy Mode's top status bar.

---

### 주요 업데이트 요약 (한국어)
- **상시 `자동해석 완료 ✓ (ms)` 상태바 + `분석 실행` / `정밀` 버튼 추가**: 데스크톱 좌측 패널과 모바일 `사물`·`구조` 탭 최상단에 실시간 자동해석 상태, 안전점수, 최대 검토비, 원클릭 **`분석 실행`** 및 **`정밀`** 버튼을 상시 배치했습니다.
- **모바일 상단바에 라벨이 보이는 `▶ 분석` 버튼 적용**: 글자 없는 플라스크 아이콘 대신 명확한 파란색 **`▶ 분석`**(`▶ Analyze`) 버튼으로 개선하고 좁은 스마트폰(`412px`)에서도 겹침 없이 깔끔하게 배치했습니다.
- **간편(Easy) 모드 상단바 개선**: **`자동해석 완료`** 배지와 **`분석 실행`** / **`정밀해석`** 바로가기 버튼을 추가했습니다.

---

### Verification
- `flutter analyze`: **0 issues**
- `flutter test`: **43 / 43 passed** (including Desktop `1440×900` & Mobile `412×915` layout tests)
