# BIM StressSim 3D v3.0 — 엔터프라이즈 건축 구조 응력 시뮬레이터

**Windows · Linux · macOS · Android** 단일 코드베이스(Flutter + Rust FFI) 엔터프라이즈 크로스플랫폼 3D 건축 구조 해석 및 BIM 연동 플랫폼입니다.

## v3.0 Phase 3 완료 기능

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

# 2. Flutter 정적 분석 및 전체 18개 검증 테스트
flutter analyze && flutter test

# 3. Linux 릴리스 빌드 (+ Rust FFI .so 번들링)
flutter build linux --release
cp native/fem_core_rs/target/release/libfem_core_rs.so build/linux/x64/release/bundle/lib/

# 4. Android 릴리스 APK 빌드
flutter build apk --release
```
