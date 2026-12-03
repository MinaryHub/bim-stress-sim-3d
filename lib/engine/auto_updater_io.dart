import 'dart:convert';
import 'dart:io';

import 'version_manager.dart';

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

/// Cross-platform (Windows / macOS / Linux / Android) GitHub Releases Auto-Updater.
class AutoUpdaterService {
  static String get currentPlatformLabel {
    if (Platform.isWindows) return 'Windows x64';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isLinux) return 'Linux x64';
    return Platform.operatingSystem;
  }

  /// Selects the release asset matching the current operating system.
  static ReleaseAssetInfo? matchAssetForCurrentOs(
    List<ReleaseAssetInfo> assets,
  ) {
    final pattern = Platform.isWindows
        ? 'windows'
        : Platform.isMacOS
            ? 'macos'
            : Platform.isAndroid
                ? '.apk'
                : 'linux';
    for (final a in assets) {
      if (a.name.toLowerCase().contains(pattern)) {
        return a;
      }
    }
    return null;
  }

  /// Parses raw GitHub `/releases/latest` JSON payload into an UpdateCheckResult.
  static UpdateCheckResult parseReleaseJson(
    Map<String, dynamic> json, {
    String? overrideCurrentVersion,
  }) {
    final currentStr = overrideCurrentVersion ?? AppVersionInfo.currentVersion;
    final rawTag = (json['tag_name'] as String?) ?? currentStr;
    final latestSemVer = SemVer.parse(rawTag);
    final currentSemVer = SemVer.parse(currentStr);

    final rawAssets = (json['assets'] as List<dynamic>?) ?? [];
    final assets = rawAssets
        .whereType<Map<String, dynamic>>()
        .map(
          (a) => ReleaseAssetInfo(
            name: (a['name'] as String?) ?? '',
            downloadUrl: (a['browser_download_url'] as String?) ?? '',
            sizeBytes: ((a['size'] as num?) ?? 0).toInt(),
          ),
        )
        .where((a) => a.name.isNotEmpty && a.downloadUrl.isNotEmpty)
        .toList();

    return UpdateCheckResult(
      success: true,
      hasUpdate: latestSemVer > currentSemVer,
      currentVersion: currentStr,
      latestVersion: latestSemVer.toString(),
      releaseTitle: (json['name'] as String?) ?? 'Release $rawTag',
      releaseNotes: (json['body'] as String?) ?? '',
      releasePageUrl:
          (json['html_url'] as String?) ?? AppVersionInfo.releasesWebUrl,
      publishedAt: (json['published_at'] as String?) ?? '',
      platformLabel: currentPlatformLabel,
      matchedAsset: matchAssetForCurrentOs(assets),
    );
  }

  /// Queries GitHub Releases API to check whether a newer version is available.
  static Future<UpdateCheckResult> checkForUpdate() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final req =
          await client.getUrl(Uri.parse(AppVersionInfo.latestReleaseApiUrl));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set(
        'User-Agent',
        'BIM-StressSim-3D/${AppVersionInfo.currentVersion}',
      );
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();

      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          success: false,
          hasUpdate: false,
          currentVersion: AppVersionInfo.currentVersion,
          latestVersion: AppVersionInfo.currentVersion,
          releaseTitle: '',
          releaseNotes: '',
          releasePageUrl: AppVersionInfo.releasesWebUrl,
          publishedAt: '',
          platformLabel: currentPlatformLabel,
          errorMessage: 'GitHub API 응답 오류 (HTTP ${resp.statusCode})',
        );
      }

      final jsonMap = jsonDecode(body) as Map<String, dynamic>;
      return parseReleaseJson(jsonMap);
    } catch (e) {
      return UpdateCheckResult(
        success: false,
        hasUpdate: false,
        currentVersion: AppVersionInfo.currentVersion,
        latestVersion: AppVersionInfo.currentVersion,
        releaseTitle: '',
        releaseNotes: '',
        releasePageUrl: AppVersionInfo.releasesWebUrl,
        publishedAt: '',
        platformLabel: currentPlatformLabel,
        errorMessage: '업데이트 서버 연결 실패 (오프라인 모드): $e',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Streams the OS-matched release package to disk with live download progress (0.0..1.0).
  static Future<String?> downloadAsset(
    ReleaseAssetInfo asset, {
    void Function(double progress)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final dir = await _updatesDirectory();
      final outPath = '${dir.path}${Platform.pathSeparator}${asset.name}';
      final outFile = File(outPath);

      final req = await client.getUrl(Uri.parse(asset.downloadUrl));
      req.headers.set(
        'User-Agent',
        'BIM-StressSim-3D/${AppVersionInfo.currentVersion}',
      );
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return null;
      }

      final total = resp.contentLength > 0 ? resp.contentLength : asset.sizeBytes;
      int received = 0;
      final sink = outFile.openWrite();
      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();
      onProgress?.call(1.0);
      return outPath;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Opens a downloaded folder/file or URL using the OS default handler.
  static Future<bool> openLocation(String target) async {
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', target]);
        return true;
      } else if (Platform.isMacOS) {
        await Process.start('open', [target]);
        return true;
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [target]);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<Directory> _updatesDirectory() async {
    Directory dir;
    if (Platform.isAndroid) {
      dir = Directory('/storage/emulated/0/Download/BIM_StressSim_Updates');
      try {
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      } catch (_) {
        dir = Directory('${Directory.systemTemp.path}/BIM_StressSim_Updates');
      }
    } else {
      final home =
          Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        dir = Directory('$home${Platform.pathSeparator}BIM_StressSim_Updates');
      } else {
        dir = Directory(
          '${Directory.systemTemp.path}${Platform.pathSeparator}BIM_StressSim_Updates',
        );
      }
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}
