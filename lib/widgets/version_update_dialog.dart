import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/app_l10n.dart';
import '../engine/auto_updater.dart';
import '../engine/version_manager.dart';
import '../models/structural_models.dart';

/// Unified Version Management, GitHub Auto-Updater, and ISO 19650 Project Revision Manager Dialog.
class VersionUpdateDialog extends StatefulWidget {
  final SimulationResult currentResult;
  final List<ProjectRevision> revisions;
  final UpdateCheckResult? initialUpdateResult;
  final void Function(String note, Iso19650Status status) onCommitRevision;
  final ValueChanged<ProjectRevision> onRestoreRevision;
  final ValueChanged<ProjectRevision> onPromoteRevision;
  final ValueChanged<UpdateCheckResult> onUpdateChecked;
  final bool asBottomSheet;

  const VersionUpdateDialog({
    super.key,
    required this.currentResult,
    required this.revisions,
    required this.initialUpdateResult,
    required this.onCommitRevision,
    required this.onRestoreRevision,
    required this.onPromoteRevision,
    required this.onUpdateChecked,
    this.asBottomSheet = false,
  });

  @override
  State<VersionUpdateDialog> createState() => _VersionUpdateDialogState();
}

class _VersionUpdateDialogState extends State<VersionUpdateDialog> {
  int _tab = 0; // 0: Auto Update, 1: ISO 19650 Revisions, 2: Changelog
  bool _checking = false;
  bool _downloading = false;
  bool _installing = false;
  double _downloadProgress = 0.0;
  String? _downloadedPath;
  String? _installStatusMessage;
  bool _installIsWarning = false;
  PackageInstallStatus? _lastInstallStatus;
  UpdateCheckResult? _updateResult;

  final _noteCtrl = TextEditingController();
  Iso19650Status _newRevStatus = Iso19650Status.wip;

  @override
  void initState() {
    super.initState();
    _updateResult = widget.initialUpdateResult;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _runUpdateCheck() async {
    setState(() => _checking = true);
    final res = await AutoUpdaterService.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _updateResult = res;
    });
    widget.onUpdateChecked(res);
  }

  Future<void> _downloadMatchedAsset(ReleaseAssetInfo asset) async {
    setState(() {
      _downloading = true;
      _downloadProgress = 0.0;
      _downloadedPath = null;
      _installStatusMessage = null;
      _installIsWarning = false;
      _lastInstallStatus = null;
    });
    final path = await AutoUpdaterService.downloadAsset(
      asset,
      onProgress: (p) {
        if (mounted) setState(() => _downloadProgress = p);
      },
    );
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _downloadedPath = path;
      if (path == null) {
        _installStatusMessage = tr(
          'Package download failed. Check your network connection or download directly in your browser.',
          '패키지 다운로드에 실패했습니다. 네트워크 상태를 확인하거나 브라우저에서 직접 받아주세요.',
        );
        _installIsWarning = true;
      }
    });
  }

  Future<void> _installDownloadedPackage() async {
    final path = _downloadedPath;
    if (path == null || _installing) return;
    setState(() {
      _installing = true;
      _installStatusMessage = null;
      _installIsWarning = false;
      _lastInstallStatus = null;
    });
    final status = await AutoUpdaterService.installDownloadedPackage(path);
    if (!mounted) return;
    setState(() {
      _installing = false;
      _lastInstallStatus = status;
      switch (status) {
        case PackageInstallStatus.started:
          _installStatusMessage = AutoUpdaterService.isAndroid
              ? tr(
                  'Opened Android package installer. Tap [Update] to update in place while keeping your existing app data.',
                  'Android 패키지 설치 화면을 열었습니다. [업데이트]를 눌러 기존 앱을 유지한 채 바로 업데이트하세요.',
                )
              : tr(
                  'Opened the downloaded update package.',
                  '다운로드한 업데이트 패키지를 열었습니다.',
                );
          _installIsWarning = false;
        case PackageInstallStatus.permissionRequired:
          _installStatusMessage = tr(
            'Permission required: Enable "Allow from this source (Install unknown apps)" in Android Settings, then tap [Install APK Now] again.',
            '설치 권한 필요: 방금 열린 Android 설정에서 "이 출처 허용(알 수 없는 앱 설치)"을 켠 뒤, 다시 [APK 바로 설치]를 눌러주세요.',
          );
          _installIsWarning = true;
        case PackageInstallStatus.signatureMismatch:
          _installStatusMessage = tr(
            'Signature mismatch: An older temporarily signed build is installed on this device. Uninstall the old build once and install the new APK; future updates will install in place.',
            '서명 불일치 감지: 현재 기기에 설치된 구버전(임시 서명)과 새 APK의 릴리스 서명이 달라 Android가 덮어쓰기를 차단합니다. 구버전을 1회 삭제 후 새 APK를 설치하면 이후부터는 삭제 없이 바로 업데이트됩니다.',
          );
          _installIsWarning = true;
        case PackageInstallStatus.unsupported:
        case PackageInstallStatus.failed:
          _installStatusMessage = AutoUpdaterService.isAndroid
              ? tr(
                  'Could not launch APK installer. Use [Open in Browser] to download and install from GitHub Releases.',
                  'APK 설치 화면을 실행하지 못했습니다. [브라우저에서 열기]로 GitHub Releases에서 직접 다운로드해 설치해주세요.',
                )
              : tr(
                  'Could not open the file. Please run it directly from the path above.',
                  '파일을 열지 못했습니다. 위 경로에서 직접 실행해주세요.',
                );
          _installIsWarning = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final dialogW = screenSize.width > 640 ? 580.0 : screenSize.width * 0.92;
    final compactTabs = screenSize.width < 460;

    final body = Column(
      children: [
        if (widget.asBottomSheet)
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF334155),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        // Header with custom app icon
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            color: const Color(0xFF131E35),
            borderRadius: widget.asBottomSheet
                ? BorderRadius.zero
                : const BorderRadius.vertical(top: Radius.circular(14)),
            border: const Border(bottom: BorderSide(color: Color(0xFF24344F))),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/icon/app_icon.png',
                  width: 36,
                  height: 36,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.domain_rounded,
                    color: Color(0xFF38BDF8),
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Version & Auto-Update', '버전 관리 · 자동 업데이트'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${AppVersionInfo.appName} ${AppVersionInfo.displayVersion} • ${AutoUpdaterService.currentPlatformLabel}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),

        // Segmented Tabs
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SegmentedButton<int>(
            showSelectedIcon: !compactTabs,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              backgroundColor: const Color(0xFF0B1120),
              selectedBackgroundColor: const Color(0xFF38BDF8),
              selectedForegroundColor: const Color(0xFF0A0F1C),
              foregroundColor: const Color(0xFFCBD5E1),
              side: const BorderSide(color: Color(0xFF24344F)),
            ),
            segments: [
              ButtonSegment(
                value: 0,
                icon: compactTabs
                    ? null
                    : const Icon(Icons.system_update_alt_rounded, size: 15),
                label: Text(
                  compactTabs
                      ? tr('Update', '업데이트')
                      : tr('Auto Update', '자동 업데이트'),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              ButtonSegment(
                value: 1,
                icon: compactTabs
                    ? null
                    : const Icon(Icons.history_rounded, size: 15),
                label: Text(
                  compactTabs
                      ? tr('Revisions', '리비전')
                      : tr('Model Revisions', '모델 리비전'),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              ButtonSegment(
                value: 2,
                icon: compactTabs
                    ? null
                    : const Icon(Icons.article_outlined, size: 15),
                label: Text(
                  tr('Changelog', '변경 이력'),
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),

        Expanded(
          child: switch (_tab) {
            0 => _buildAutoUpdateTab(context),
            1 => _buildRevisionTab(context),
            _ => _buildChangelogTab(),
          },
        ),
      ],
    );

    if (widget.asBottomSheet) {
      return SafeArea(
        top: false,
        child: Container(
          height: screenSize.height * 0.84,
          decoration: const BoxDecoration(
            color: Color(0xFF0F172A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(color: Color(0xFF283B5E), width: 1.2),
            ),
          ),
          child: body,
        ),
      );
    }

    return Dialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF24344F)),
      ),
      child: SizedBox(
        width: dialogW,
        height: 540,
        child: body,
      ),
    );
  }

  Widget _buildAutoUpdateTab(BuildContext context) {
    final upd = _updateResult;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF24344F)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Installed Version', '현재 설치 버전'),
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                        ),
                        Text(
                          AppVersionInfo.displayVersion,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          tr(
                            'Solver Engine: ${widget.currentResult.solverEngineLabel}',
                            '해석 엔진: ${widget.currentResult.solverEngineLabel}',
                          ),
                          style: const TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _checking ? null : _runUpdateCheck,
                    icon: _checking
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(
                      _checking
                          ? tr('Checking...', '확인 중...')
                          : tr('Check Updates', '업데이트 확인'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (upd == null)
                Text(
                  tr(
                    'Check GitHub Releases (${AppVersionInfo.githubOwner}/${AppVersionInfo.githubRepo}) for the latest build.',
                    'GitHub Releases(${AppVersionInfo.githubOwner}/${AppVersionInfo.githubRepo})에서 최신 버전을 확인하세요.',
                  ),
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                )
              else if (!upd.success)
                Text(
                  upd.errorMessage ?? tr('Update check failed', '업데이트 확인 실패'),
                  style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 11.5),
                )
              else ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (upd.hasUpdate
                            ? const Color(0xFF0EA5E9)
                            : const Color(0xFF10B981))
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (upd.hasUpdate
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF10B981))
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        upd.hasUpdate
                            ? Icons.new_releases_rounded
                            : Icons.check_circle_rounded,
                        color: upd.hasUpdate
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF10B981),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          upd.hasUpdate
                              ? tr(
                                  'New version v${upd.latestVersion} available! (Current v${upd.currentVersion})',
                                  '새 버전 v${upd.latestVersion} 사용 가능! (현재 v${upd.currentVersion})',
                                )
                              : tr(
                                  'You are on the latest version (v${upd.currentVersion}). (GitHub latest: v${upd.latestVersion})',
                                  '최신 버전(v${upd.currentVersion})을 사용 중입니다. (GitHub 최신: v${upd.latestVersion})',
                                ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (upd.matchedAsset != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(
                            'OS Package: ${upd.matchedAsset!.name} (${upd.matchedAsset!.sizeLabel})',
                            'OS 패키지: ${upd.matchedAsset!.name} (${upd.matchedAsset!.sizeLabel})',
                          ),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _downloading
                            ? null
                            : () => _downloadMatchedAsset(upd.matchedAsset!),
                        icon: const Icon(Icons.download_rounded, size: 15),
                        label: Text(
                          _downloading
                              ? tr('Downloading...', '다운로드 중...')
                              : tr('Download', '자동 다운로드'),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_downloading) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _downloadProgress),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'Download progress: ${(_downloadProgress * 100).toStringAsFixed(0)}%',
                      '다운로드 진행률: ${(_downloadProgress * 100).toStringAsFixed(0)}%',
                    ),
                    style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                  ),
                ],
                if (_downloadedPath != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    tr('Downloaded: $_downloadedPath', '다운로드 완료: $_downloadedPath'),
                    style: const TextStyle(color: Color(0xFF10B981), fontSize: 11),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _installing ? null : _installDownloadedPackage,
                      icon: Icon(
                        AutoUpdaterService.isAndroid
                            ? Icons.install_mobile_rounded
                            : Icons.folder_open_rounded,
                        size: 16,
                      ),
                      label: Text(
                        _installing
                            ? tr('Opening installer...', '설치 화면 여는 중...')
                            : AutoUpdaterService.isAndroid
                                ? tr('Install APK Now (Update)', 'APK 바로 설치 (업데이트)')
                                : tr('Open Downloaded Package', '다운로드 패키지 열기'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
                if (_installStatusMessage != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: (_installIsWarning
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981))
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (_installIsWarning
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF10B981))
                            .withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _installStatusMessage!,
                          style: TextStyle(
                            color: _installIsWarning
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFA7F3D0),
                            fontSize: 11,
                          ),
                        ),
                        if (_lastInstallStatus ==
                            PackageInstallStatus.signatureMismatch) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () =>
                                AutoUpdaterService.requestUninstallSelf(),
                            icon: const Icon(Icons.delete_outline_rounded, size: 14),
                            label: Text(
                              tr('Open Uninstall Screen', '구버전 앱 삭제 화면 열기'),
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: upd.releasePageUrl),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr('Release URL copied.', '릴리스 URL이 복사되었습니다.'),
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.link_rounded, size: 14),
                      label: Text(
                        tr('Copy Release URL', '릴리스 URL 복사'),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          AutoUpdaterService.openLocation(upd.releasePageUrl),
                      icon: const Icon(Icons.open_in_new_rounded, size: 14),
                      label: Text(
                        tr('Open in Browser', '브라우저에서 열기'),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
                if (AutoUpdaterService.isAndroid) ...[
                  const SizedBox(height: 10),
                  Text(
                    tr(
                      'Note: If an older v3.3.0 or earlier build (temporary signing) is installed, uninstall it once before installing the new APK. From v3.3.1 onward, fixed release signing enables direct in-place updates.',
                      '※ v3.3.0 이하(임시 서명) 버전이 설치된 경우 1회 기존 앱 삭제 후 새 APK를 설치해야 하며, v3.3.1부터는 고정 릴리스 서명으로 삭제 없이 바로 업데이트됩니다.',
                    ),
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRevisionTab(BuildContext context) {
    final nextCode =
        ProjectRevisionManager.nextRevisionCode(widget.revisions, _newRevStatus);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF24344F)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _noteCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        decoration: InputDecoration(
                          labelText: tr('New Revision Note ($nextCode)', '새 리비전 메모 ($nextCode)'),
                          hintText: tr(
                            'e.g., Added 3F server rack load & beam retrofit',
                            '예: 3층 서버랙 하중 반영 및 보 단면 보강',
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<Iso19650Status>(
                      value: _newRevStatus,
                      dropdownColor: const Color(0xFF142038),
                      style: const TextStyle(color: Colors.white, fontSize: 11.5),
                      items: Iso19650Status.values
                          .map(
                            (s) => DropdownMenuItem(
                              value: s,
                              child: Text('${s.code} ${s.name.toUpperCase()}'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _newRevStatus = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () {
                    widget.onCommitRevision(_noteCtrl.text, _newRevStatus);
                    _noteCtrl.clear();
                    setState(() {});
                  },
                  icon: const Icon(Icons.save_outlined, size: 15),
                  label: Text(
                    tr(
                      'Save Current BIM Revision ($nextCode • ${_newRevStatus.label})',
                      '현재 BIM 모델 리비전 저장 ($nextCode • ${_newRevStatus.label})',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: widget.revisions.isEmpty
              ? Center(
                  child: Text(
                    tr('No saved revisions yet.', '저장된 리비전이 없습니다.'),
                    style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  itemCount: widget.revisions.length,
                  itemBuilder: (ctx, i) {
                    // Display newest first
                    final rev = widget.revisions[widget.revisions.length - 1 - i];
                    final statusColor = switch (rev.status) {
                      Iso19650Status.wip => const Color(0xFF94A3B8),
                      Iso19650Status.shared => const Color(0xFF38BDF8),
                      Iso19650Status.published => const Color(0xFF10B981),
                    };
                    final ts =
                        '${rev.timestamp.hour.toString().padLeft(2, '0')}:${rev.timestamp.minute.toString().padLeft(2, '0')}';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0C1322),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: const Color(0xFF1F2F4D)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Text(
                                  '${rev.revisionCode} • ${rev.status.code}',
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  rev.note,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                ts,
                                style: const TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${rev.isoFileName} • KDS ${rev.maxCodeRatio.toStringAsFixed(2)} • δ=${rev.maxDeflectionMm.toStringAsFixed(1)}mm',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 10,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (rev.status != Iso19650Status.published)
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () {
                                    widget.onPromoteRevision(rev);
                                    setState(() {});
                                  },
                                  icon: const Icon(
                                    Icons.verified_outlined,
                                    size: 14,
                                    color: Color(0xFF10B981),
                                  ),
                                  label: Text(
                                    tr('Promote (C)', '승인 승격(C)'),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 6),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () {
                                  widget.onRestoreRevision(rev);
                                  Navigator.pop(context);
                                },
                                icon: const Icon(Icons.restore_rounded, size: 14),
                                label: Text(
                                  tr('Restore Revision', '이 버전으로 복원'),
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildChangelogTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: AppVersionInfo.changelog.map((entry) {
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF24344F)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      entry.version,
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    entry.date,
                    style: const TextStyle(color: Color(0xFF64748B), fontSize: 10.5),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ...entry.highlights.map(
                (h) => Padding(
                  padding: const EdgeInsets.only(bottom: 2.5),
                  child: Text(
                    '• $h',
                    style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
