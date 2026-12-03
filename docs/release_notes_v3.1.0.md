# BIM StressSim 3D v3.1.0 — 자동 업데이트 · ISO 19650 버전관리 · 전용 앱 아이콘

**Windows · macOS · Linux · Android** 크로스플랫폼 3D 건축 구조 응력 시뮬레이터 `v3.1.0` 릴리스입니다.

## v3.1.0 주요 업데이트

- **GitHub Releases 자동 업데이트 (`AutoUpdaterService`)**:
  - 앱 실행 시 및 수동 확인 시 GitHub Releases API에서 최신 버전을 자동 비교(SemVer)
  - 실행 중인 OS(Windows `.zip`, macOS `.zip`, Linux `.tar.gz`, Android `.apk`)에 맞는 패키지를 자동 매칭해 진행률 표시와 함께 다운로드
- **버전 관리 및 ISO 19650 모델 리비전 매니저 (`VersionUpdateDialog`)**:
  - 앱 상단 버전 칩(`v3.1.0 • 리비전`)에서 자동 업데이트·모델 리비전·변경 이력(Changelog) 통합 관리
  - ISO 19650 CDE 상태(`S0 WIP` → `S3 Shared` → `A1 Published`)별 리비전(`P01`, `P02`, `C01`) 커밋, 승인 승격 및 원클릭 복원
- **전 플랫폼 커스텀 앱 아이콘 적용**:
  - 3D 구조 골조 응력 히트맵 테마 전용 아이콘을 Windows(`.ico`), macOS(`.appiconset`), Linux(GTK 아이콘), Android(`mipmap-*`), Web(`favicon`/`Icon-*`) 전 플랫폼에 적용
- **실행 화면 스크린샷 갤러리(`screenshots/`) 추가**:
  - 데스크톱 3단 CAE 워크스테이션(3D 응력 컨투어, 철골 KDS 41 인스펙터, 버전·자동업데이트 관리자) 및 Android 모바일 3D 뷰포트 실사 스크린샷 수록
