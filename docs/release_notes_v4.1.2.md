## BIM StressSim 3D v4.1.2 — Official Windows x64 Setup Installer (`.exe`) Release

### What's New in v4.1.2

1. **Official Windows x64 Setup Installer (`BIM-StressSim-3D-v4.1.2-windows-x64-setup.exe`)**
   - Built automatically with **Inno Setup 6** (bundled with native Rust FFI `fem_core_rs.dll` + Flutter Windows x64 runtime).
   - Supports both per-user (no admin required) and system-wide installation, Start Menu & Desktop shortcuts, clean in-place upgrades via stable AppId, and Windows Add/Remove Programs uninstaller.
   - Registers `.bims` project file association so double-clicking saved project files opens BIM StressSim 3D directly.
   - Portable archive (`BIM-StressSim-3D-v4.1.2-windows-x64.zip`) continues to be included alongside the `.exe` installer.

2. **Windows Auto-Updater Improvement**
   - `AutoUpdaterService` now automatically prefers the `.exe` Setup Installer on Windows when checking GitHub Releases (falling back to `.zip` if unavailable).

---

### 주요 업데이트 요약 (한국어)
- **Windows x64 공식 설치 파일(`.exe`) 제공**: `BIM-StressSim-3D-v4.1.2-windows-x64-setup.exe` (Inno Setup 6 기반 — Rust FFI `fem_core_rs.dll` 포함, 시작 메뉴·바탕화면 바로가기, 관리자 권한 없이도 사용자별 설치 가능, `.bims` 프로젝트 파일 연결 및 깔끔한 업그레이드/제거 지원)
- **기존 포터블 ZIP 병행 제공**: 무설치 실행을 원하시는 분을 위해 `BIM-StressSim-3D-v4.1.2-windows-x64.zip`도 함께 제공합니다.
- **Windows 인앱 자동 업데이트 개선**: Windows에서 새 버전 확인 시 `.exe` 설치 파일을 우선 매칭하도록 개선했습니다.
