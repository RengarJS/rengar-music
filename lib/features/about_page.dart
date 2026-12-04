import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/features/global_notifications.dart';

/// Displays the release changelog and lets the user choose whether to download
/// and install the update with a circular progress dialog.
Future<void> showAppUpdateDialog(
  BuildContext context, {
  required AppUpdateService service,
  required UpdateCheckResult checkResult,
  void Function(String message)? onMessage,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (ctx) => _AppUpdateDialog(
    service: service,
    checkResult: checkResult,
    onMessage:
        onMessage ??
        (text) {
          GlobalNotifications.maybeOf(context)?.showMessage(text);
        },
  ),
);

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.updateService});

  final AppUpdateService? updateService;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  AppUpdateService? _resolvedService;
  AppVersionInfo? _version;
  bool _checking = false;
  String? _statusText;

  AppUpdateService get _updateService => _resolvedService!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolvedService != null) return;
    if (widget.updateService != null) {
      _resolvedService = widget.updateService!;
    } else {
      try {
        _resolvedService = ProviderScope.containerOf(
          context,
          listen: false,
        ).read(appUpdateServiceProvider);
      } catch (_) {
        _resolvedService = AppUpdateService();
      }
    }
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final info = await _updateService.getCurrentVersion();
    if (!mounted) return;
    setState(() => _version = info);
  }

  void _notify(String text) {
    final notifications = GlobalNotifications.maybeOf(context);
    if (notifications != null) {
      notifications.showMessage(text);
    }
    if (mounted) {
      setState(() => _statusText = text);
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _statusText = '正在从 GitHub 检查更新…';
    });
    try {
      final result = await _updateService.checkForUpdate(
        currentVersion: _version,
      );
      if (!mounted) return;
      if (_version == null || _version!.normalizedVersion.isEmpty) {
        _version = result.currentVersion;
      }
      setState(() => _checking = false);
      if (!result.hasUpdate) {
        final currentLabel = result.currentVersion.normalizedVersion.isNotEmpty
            ? '（${result.currentVersion.displayVersion}）'
            : '';
        _notify('当前已是最新版本$currentLabel');
        return;
      }
      setState(() {
        _statusText = '发现新版本 ${result.latestRelease.displayVersion}';
      });
      await showAppUpdateDialog(
        context,
        service: _updateService,
        checkResult: result,
        onMessage: _notify,
      );
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() => _checking = false);
      _notify(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _checking = false);
      _notify('检查更新失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final versionText = _version == null
        ? '正在获取版本号…'
        : '当前版本 ${_version!.displayVersion}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      children: [
        Center(
          child: CircleAvatar(
            radius: 36,
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            child: const Icon(Icons.music_note_rounded, size: 36),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'RengarMusic',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Center(
          child: Container(
            key: const ValueKey('about_version_badge'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              versionText,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '一款音乐管理与播放工具',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 32),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('在这里管理音乐、歌单和音源，享受属于你的聆听时光。'),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(
          key: const ValueKey('check_update_button'),
          onPressed: _checking ? null : _checkForUpdates,
          icon: _checking
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.system_update_alt_rounded),
          label: Text(_checking ? '正在检查更新…' : '获取更新'),
        ),
        if (_statusText != null) ...[
          const SizedBox(height: 8),
          Text(
            _statusText!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

enum _UpdateDialogPhase { available, downloading, completed, failed }

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({
    required this.service,
    required this.checkResult,
    required this.onMessage,
  });

  final AppUpdateService service;
  final UpdateCheckResult checkResult;
  final void Function(String message) onMessage;

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  _UpdateDialogPhase _phase = _UpdateDialogPhase.available;
  UpdateDownloadProgress _progress = const UpdateDownloadProgress(
    receivedBytes: 0,
  );
  UpdateCancelToken? _cancelToken;
  File? _downloadedFile;
  String? _errorMessage;
  String? _installHint;
  bool _actionBusy = false;

  AppRelease get _release => widget.checkResult.latestRelease;
  ReleaseAsset? get _asset => widget.checkResult.asset;
  UpdateInstallMode get _installMode => widget.checkResult.installMode;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startDownload() async {
    final asset = _asset;
    if (asset == null) return;
    _cancelToken?.cancel();
    final token = UpdateCancelToken();
    _cancelToken = token;
    setState(() {
      _phase = _UpdateDialogPhase.downloading;
      _progress = UpdateDownloadProgress(
        receivedBytes: 0,
        totalBytes: asset.size,
      );
      _downloadedFile = null;
      _errorMessage = null;
      _installHint = null;
    });

    try {
      final file = await widget.service.downloadUpdate(
        _release,
        asset,
        cancelToken: token,
        onProgress: (progress) {
          if (!mounted || token.isCancelled) return;
          setState(() => _progress = progress);
        },
      );
      if (!mounted || token.isCancelled) return;
      setState(() {
        _downloadedFile = file;
        _phase = _UpdateDialogPhase.completed;
      });
    } on UpdateCancelledException {
      // Dialog was closed or cancelled by user.
    } on AppUpdateException catch (error) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _phase = _UpdateDialogPhase.failed;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _phase = _UpdateDialogPhase.failed;
        _errorMessage = '下载更新失败，请稍后重试';
      });
    }
  }

  void _cancelAndClose() {
    _cancelToken?.cancel();
    Navigator.of(context).pop();
  }

  Future<void> _handlePrimaryInstall() async {
    final file = _downloadedFile;
    if (file == null || _actionBusy) return;
    setState(() {
      _actionBusy = true;
      _errorMessage = null;
    });
    try {
      final result = await widget.service.installUpdate(file);
      if (!mounted) return;
      if (result.status == InstallActionStatus.permissionRequired) {
        setState(() {
          _actionBusy = false;
          _installHint =
              result.message ?? '请允许安装未知应用后，返回并再次点击“安装更新”';
        });
        return;
      }
      if (result.shouldExit) {
        widget.onMessage('正在启动安装程序…');
        setState(() {
          _actionBusy = false;
          _installHint = '安装程序已启动，应用即将退出以完成覆盖安装。';
        });
        await Future<void>.delayed(const Duration(milliseconds: 250));
        widget.service.exitApp();
        return;
      }
      setState(() => _actionBusy = false);
      if (_installMode == UpdateInstallMode.macosDiskImage) {
        setState(() {
          _installHint = '已打开 DMG 安装包，请将 RengarMusic 拖入“应用程序”文件夹替换。';
        });
      } else if (_installMode == UpdateInstallMode.iosSigningTool) {
        setState(() {
          _installHint = '已打开系统选择面板，请选择签名工具完成安装。';
        });
      }
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _actionBusy = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _actionBusy = false;
        _errorMessage = '无法启动安装更新，请重试';
      });
    }
  }

  Future<void> _revealDownloadedFile() async {
    final file = _downloadedFile;
    if (file == null || _actionBusy) return;
    setState(() {
      _actionBusy = true;
      _errorMessage = null;
    });
    try {
      await widget.service.revealFile(file);
      if (!mounted) return;
      setState(() => _actionBusy = false);
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _actionBusy = false;
        _errorMessage = error.message;
      });
    }
  }

  Future<void> _openReleasePage() async {
    try {
      await widget.service.openUrl(_release.htmlUrl);
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    }
  }

  Future<void> _copyReleaseUrl() async {
    await Clipboard.setData(ClipboardData(text: _release.htmlUrl.toString()));
    if (!mounted) return;
    widget.onMessage('已复制发布页链接');
  }

  String _titleText() => switch (_phase) {
    _UpdateDialogPhase.available => '发现新版本 ${_release.displayVersion}',
    _UpdateDialogPhase.downloading => '正在下载 ${_release.displayVersion}',
    _UpdateDialogPhase.completed => '更新包已就绪（${_release.displayVersion}）',
    _UpdateDialogPhase.failed => '下载更新失败',
  };

  String _completedDescription() {
    if (_installHint != null) return _installHint!;
    return switch (_installMode) {
      UpdateInstallMode.directInstall
          when widget.checkResult.platform == UpdatePlatform.windows =>
        '安装程序已就绪，点击“安装更新”将启动安装向导并自动退出当前应用。',
      UpdateInstallMode.directInstall =>
        '安装包已就绪，点击“安装更新”立即启动系统安装器。',
      UpdateInstallMode.iosSigningTool =>
        'IPA 安装包已下载，点击“使用签名工具打开”可自行选择签名工具或应用打开。',
      UpdateInstallMode.macosDiskImage =>
        'DMG 安装包已下载，点击“打开安装包”后将 RengarMusic 拖入“应用程序”文件夹替换即可更新。',
      UpdateInstallMode.revealFile =>
        '更新包已下载，请打开文件所在目录手动安装。',
      UpdateInstallMode.openReleasePage =>
        '当前平台暂无自动安装包，请前往 GitHub 发布页下载。',
    };
  }

  String _primaryButtonLabel() => switch (_installMode) {
    UpdateInstallMode.directInstall => '安装更新',
    UpdateInstallMode.iosSigningTool => '使用签名工具打开',
    UpdateInstallMode.macosDiskImage => '打开安装包',
    UpdateInstallMode.revealFile => '打开文件位置',
    UpdateInstallMode.openReleasePage => '前往发布页',
  };

  Widget _buildCircularIndicator(ThemeData theme) {
    final scheme = theme.colorScheme;
    if (_phase == _UpdateDialogPhase.completed) {
      return SizedBox(
        width: 108,
        height: 108,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 108,
              height: 108,
              child: CircularProgressIndicator(
                key: const ValueKey('update_circular_progress'),
                value: 1,
                strokeWidth: 7,
                strokeCap: StrokeCap.round,
                backgroundColor: scheme.surfaceContainerHighest,
                color: scheme.primary,
              ),
            ),
            Icon(Icons.check_rounded, size: 42, color: scheme.primary),
          ],
        ),
      );
    }

    if (_phase == _UpdateDialogPhase.failed) {
      return SizedBox(
        width: 108,
        height: 108,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 108,
              height: 108,
              child: CircularProgressIndicator(
                value: 1,
                strokeWidth: 7,
                color: scheme.errorContainer,
              ),
            ),
            Icon(Icons.error_outline_rounded, size: 42, color: scheme.error),
          ],
        ),
      );
    }

    final fraction = _progress.fraction;
    final percentText = fraction == null
        ? '下载中'
        : '${(fraction * 100).round()}%';

    return SizedBox(
      width: 108,
      height: 108,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 108,
            height: 108,
            child: CircularProgressIndicator(
              key: const ValueKey('update_circular_progress'),
              value: fraction,
              strokeWidth: 7,
              strokeCap: StrokeCap.round,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          Text(
            percentText,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChangelogSection(ThemeData theme, {double maxHeight = 200}) {
    final notes = _release.notes.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '更新日志',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          key: const ValueKey('update_changelog_box'),
          constraints: BoxConstraints(maxHeight: maxHeight),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            child: Text(
              notes.isEmpty ? '本次发布未提供更新日志。' : notes,
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.5,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildActions() {
    switch (_phase) {
      case _UpdateDialogPhase.available:
        if (_asset == null) {
          return [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('暂不更新'),
            ),
            TextButton(onPressed: _copyReleaseUrl, child: const Text('复制链接')),
            FilledButton(
              onPressed: _openReleasePage,
              child: const Text('前往发布页'),
            ),
          ];
        }
        return [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('暂不更新'),
          ),
          FilledButton(
            key: const ValueKey('confirm_update_button'),
            onPressed: _startDownload,
            child: const Text('立即更新'),
          ),
        ];
      case _UpdateDialogPhase.downloading:
        return [
          TextButton(onPressed: _cancelAndClose, child: const Text('取消')),
        ];
      case _UpdateDialogPhase.failed:
        return [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          TextButton(onPressed: _openReleasePage, child: const Text('前往发布页')),
          FilledButton(onPressed: _startDownload, child: const Text('重试')),
        ];
      case _UpdateDialogPhase.completed:
        return [
          TextButton(
            onPressed: _actionBusy ? null : () => Navigator.of(context).pop(),
            child: Text(
              _installMode == UpdateInstallMode.directInstall ? '稍后' : '关闭',
            ),
          ),
          if (_installMode == UpdateInstallMode.macosDiskImage)
            TextButton(
              onPressed: _actionBusy ? null : _revealDownloadedFile,
              child: const Text('在访达中显示'),
            ),
          FilledButton(
            key: const ValueKey('update_install_button'),
            onPressed: _actionBusy ? null : _handlePrimaryInstall,
            child: Text(_primaryButtonLabel()),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = widget.checkResult.currentVersion;
    final total = _progress.totalBytes;
    final sizeText = total != null && total > 0
        ? '${formatByteSize(_progress.receivedBytes)} / ${formatByteSize(total)}'
        : _progress.receivedBytes > 0
        ? '已下载 ${formatByteSize(_progress.receivedBytes)}'
        : '正在连接下载服务器…';

    return PopScope(
      canPop: _phase != _UpdateDialogPhase.downloading,
      child: AlertDialog(
        title: Text(_titleText(), textAlign: TextAlign.center),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_phase == _UpdateDialogPhase.available) ...[
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (current.normalizedVersion.isNotEmpty)
                      Text(
                        '${current.displayVersion} → ${_release.displayVersion}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (_asset?.size != null)
                      Text(
                        '大小 ${formatByteSize(_asset!.size!)}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildChangelogSection(theme),
                if (_asset == null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '当前平台暂无自动安装包，可前往 GitHub 发布页手动下载。',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
              if (_phase == _UpdateDialogPhase.downloading) ...[
                const SizedBox(height: 8),
                Center(child: _buildCircularIndicator(theme)),
                const SizedBox(height: 16),
                if (_asset != null)
                  Text(
                    _asset!.name,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  sizeText,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              if (_phase == _UpdateDialogPhase.completed) ...[
                const SizedBox(height: 8),
                Center(child: _buildCircularIndicator(theme)),
                const SizedBox(height: 16),
                Text(
                  _completedDescription(),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
              if (_phase == _UpdateDialogPhase.failed) ...[
                const SizedBox(height: 8),
                Center(child: _buildCircularIndicator(theme)),
                const SizedBox(height: 16),
                Text(
                  _errorMessage ?? '下载更新失败，请重试',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: _buildActions(),
      ),
    );
  }
}
