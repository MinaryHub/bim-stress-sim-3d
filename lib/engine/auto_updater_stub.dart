import 'version_manager.dart';

enum PackageInstallStatus {
  started,
  permissionRequired,
  signatureMismatch,
  unsupported,
  failed,
}

class ReleaseAssetInfo {
  final String name;
  final String downloadUrl;
  final int sizeBytes;

  const ReleaseAssetInfo({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  String get sizeLabel => '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class UpdateCheckResult {
  final bool success;
  final bool hasUpdate;
  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String releaseNotes;
  final String releasePageUrl;
  final String publishedAt;
  final String platformLabel;
  final ReleaseAssetInfo? matchedAsset;
  final String? errorMessage;

  const UpdateCheckResult({
    required this.success,
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.releasePageUrl,
    required this.publishedAt,
    required this.platformLabel,
    this.matchedAsset,
    this.errorMessage,
  });
}

/// Web fallback stub for AutoUpdaterService.
class AutoUpdaterService {
  static bool get isAndroid => false;
  static String get currentPlatformLabel => 'Web Browser';

  static Future<UpdateCheckResult> checkForUpdate() async {
    return UpdateCheckResult(
      success: true,
      hasUpdate: false,
      currentVersion: AppVersionInfo.currentVersion,
      latestVersion: AppVersionInfo.currentVersion,
      releaseTitle: 'BIM StressSim 3D v${AppVersionInfo.currentVersion}',
      releaseNotes: '웹 버전은 항상 최신 빌드가 제공됩니다. 데스크톱/Android 설치 파일은 GitHub Releases에서 다운로드하세요.',
      releasePageUrl: AppVersionInfo.releasesWebUrl,
      publishedAt: '',
      platformLabel: currentPlatformLabel,
    );
  }

  static Future<String?> downloadAsset(
    ReleaseAssetInfo asset, {
    void Function(double progress)? onProgress,
  }) async {
    return null;
  }

  static Future<PackageInstallStatus> installDownloadedPackage(
    String filePath,
  ) async =>
      PackageInstallStatus.unsupported;

  static Future<bool> requestUninstallSelf() async => false;

  static Future<bool> openLocation(String target) async => false;
}

