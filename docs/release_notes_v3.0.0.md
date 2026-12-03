# BIM StressSim 3D v3.0.0 — 엔터프라이즈 건축 구조 응력 시뮬레이터

**Windows · macOS · Linux · Android** 단일 코드베이스(Flutter + Rust FFI) 크로스플랫폼 3D 건축 구조 내부 하중 및 횡하중 응력 시뮬레이터 정식 릴리스입니다.

## 다운로드 안내 (플랫폼별 패키지)

| 플랫폼 | 파일명 | 포함 구성 |
| :--- | :--- | :--- |
| **Windows (x64)** | `BIM-StressSim-3D-v3.0.0-windows-x64.zip` | `bim_stress_sim.exe` + Rust FFI `fem_core_rs.dll` |
| **macOS** | `BIM-StressSim-3D-v3.0.0-macos-universal.zip` | `BIM_StressSim_3D.app` + Rust FFI `libfem_core_rs.dylib` |
| **Linux (x64)** | `BIM-StressSim-3D-v3.0.0-linux-x64.tar.gz` | `bim_stress_sim` + Rust FFI `lib/libfem_core_rs.so` |
| **Android** | `BIM-StressSim-3D-v3.0.0-android.apk` | Android 릴리스 APK |
| **무결성 검증** | `SHA256SUMS.txt` | 전 플랫폼 SHA-256 체크섬 |

## 주요 기능

- **Rust 네이티브 FFI 고속 FEM 솔버 (`fem_core_rs`)**: `-O3` · LTO 최적화 Banded Cholesky SPD & Sparse CSR PCG 선형 솔버 (Dart FFI 자동 로드 + 미지원 환경 순수 Dart 폴백)
- **3D 직접강성법(DSM) 공간 골조 + 2D Q4 Shell 코어 전단벽**: 6-DOF/절점 3D 골조, 2×2 가우스 적분 4절점 평면응력 코어 전단벽, 비정형 가변 스팬·층고, 개별 부재 단면 교체 및 2차 보 양단 힌지(`Beam End Release`)
- **KDS 41 설계강도 코드체크**:
  - RC (`KDS 41 20 00`): SD400 철근비 기반 Whitney 휨강도($\phi M_n$), 전단강도, 기둥 P-M-M 상관도, Branson 유효관성모멘트($I_e$) 장기처짐, 슬래브 2방향 펀칭전단
  - 강구조 (`KDS 41 30 00`): 기둥 좌굴($KL/r$), 보 횡비틀림좌굴(LTB), H1-1a/b PMM 조합응력비, 웨브 전단강도
- **내부 하중 & 지진/풍 횡하중 + P-Delta 2차 효과**:
  - 바닥 자중/SDL/활하중(체커보드 패턴), 장비 집중하중, 조적벽 선하중, 구역 부분 면하중
  - KDS 41 17 00 등가정적 지진하중(`Ex`/`Ey`), KDS 41 12 00 설계풍하중(`Wx`), 반복 P-Delta 2차 기하강성($K_G$), 층간변위각($\Delta/h \le 0.015$) 차트
- **인터랙티브 3D CAE 뷰포트 & BEP QA/QC**:
  - 3D 응력비/조합응력/von Mises/처짐 컨투어 + **3D 휨모멘트도(BMD) / 전단력도(SFD)** 오버레이 + **ISO 19650 3D RFI 핀**
  - 보강 전/후 대안 비교(Baseline Snapshot) + Undo/Redo + QA/QC Gate 1~3 자동 검증
- **양방향 BIM/CAE 입출력**:
  - **openBIM IFC 4.3 STEP 파서**, **2D CAD `.dxf` 그리드 파서**, **midas Gen `.mgt` 양방향 입출력**, **midas Gen NX REST API(`MAPI-Key`) 실시간 전송**, 제출용 인쇄/PDF 검토서(`.html`), 부재표(`.csv`), 프로젝트 저장(`.bims`)

## 검증 현황
- Rust 단위 테스트 `2/2 PASS` · Flutter 정적 분석 `0 issues` · Flutter FEM/KDS 41/벤치마크/UI 테스트 `18/18 PASS`
- GitHub Actions 4개 OS(Windows · macOS · Linux · Android) 빌드 전원 성공
