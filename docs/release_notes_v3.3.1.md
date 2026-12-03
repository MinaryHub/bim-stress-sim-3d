## BIM StressSim 3D v3.3.1 — Android 업데이트 설치 오류 수정 & 인앱 APK 설치 지원

### 주요 수정 사항
1. **Android 영구 릴리스 서명(Release Signing) 적용 (`INSTALL_FAILED_UPDATE_INCOMPATIBLE` 해결)**
   - 기존 `v3.0.0 ~ v3.3.0` 빌드는 CI 실행마다 매번 새로 생성되는 임시 Debug Keystore로 서명되어, 기존 앱 위에 새 APK를 덮어쓰기 업데이트할 수 없는 문제가 있었습니다.
   - 이제 모든 Android 릴리스 APK는 고정된 2048-bit RSA Release Keystore로 서명되어 `v3.3.1` 이후 버전부터는 **앱을 삭제하지 않고도 바로 업데이트**할 수 있습니다.
2. **Android 인앱 APK 다운로드 & 바로 설치(FileProvider) 구현**
   - Android 10~15 Scoped Storage 전용 다운로드 경로(`getExternalFilesDir(DIRECTORY_DOWNLOADS)`)로 전환하여 저장소 권한 오류를 제거했습니다.
   - `AndroidManifest.xml`에 `INTERNET` / `REQUEST_INSTALL_PACKAGES` 권한과 `FileProvider`를 추가하고, 자동 업데이트 창에 **[APK 바로 설치 (업데이트)]** 버튼을 연결했습니다.
   - Android 8.0+에서 "알 수 없는 앱 설치" 권한이 꺼져 있을 경우 시스템 권한 설정 화면을 자동으로 열고 안내합니다.

### ⚠️ 기존 Android 사용자 안내 (최초 1회)
- 기존에 `v3.0.0 ~ v3.3.0`(임시 서명 버전)이 설치되어 있는 경우, Android 보안 정책상 서명 키가 다르기 때문에 **이번 `v3.3.1` 설치 시 1회만 기존 앱을 삭제 후 새 APK를 설치**해주세요.
- `v3.3.1` 설치 이후부터는 앱 내 **[업데이트 확인] → [자동 다운로드] → [APK 바로 설치]**로 기존 앱을 삭제하지 않고 바로 덮어쓰기 업데이트가 가능합니다.
