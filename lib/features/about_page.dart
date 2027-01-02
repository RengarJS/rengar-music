import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/settings_action.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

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
    GlobalNotifications.maybeOf(context)?.showMessage(text);
  }

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() => _checking = true);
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
    final silk = context.silk;
    final versionText = _version == null
        ? '正在获取版本号…'
        : '当前版本 ${_version!.displayVersion}';
    return ListView(
      padding: settingsIsWide(context)
          ? const EdgeInsets.fromLTRB(16, 18, 16, 28)
          : const EdgeInsets.fromLTRB(16, 30, 16, 36),
      children: [
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: silk.accentGlow.withValues(alpha: 0.5),
                  blurRadius: 32,
                  spreadRadius: -8,
                  offset: const Offset(0, 16),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/app_icon.png',
                width: 76,
                height: 76,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'RengarMusic',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Container(
            key: const ValueKey('about_version_badge'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: silk.accentSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: silk.chipActiveBorder, width: 0.8),
            ),
            child: Text(
              versionText,
              style: theme.textTheme.labelMedium?.copyWith(
                color: silk.accentText,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '一款音乐管理与播放工具',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: GlassCard(
              radius: 18,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: Text(
                  '在这里管理音乐、歌单和音源，享受属于你的聆听时光。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    height: 1.6,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: GlassButton.primary(
            key: const ValueKey('check_update_button'),
            onPressed: _checking ? null : _checkForUpdates,
            icon: _checking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(SolarIconsOutline.cloudDownload, size: 18),
            label: Text(_checking ? '正在检查更新…' : '检查更新'),
          ),
        ),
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
        widget.onMessage(error.message);
      });
    } catch (_) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _phase = _UpdateDialogPhase.failed;
        _errorMessage = '下载更新失败，请稍后重试';
        widget.onMessage(_errorMessage!);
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
      final result = await widget.service.installUpdate(file, asset: _asset!);
      if (!mounted) return;
      if (result.status == InstallActionStatus.permissionRequired) {
        setState(() {
          _actionBusy = false;
          _installHint = result.message ?? '请允许安装未知应用后，返回并再次点击“安装更新”';
        });
        return;
      }
      if (result.shouldExit) {
        widget.onMessage('正在启动安装程序…');
        setState(() {
          _installHint = '安装程序已启动，更新完成后将自动重启应用。';
        });
        await Future<void>.delayed(const Duration(milliseconds: 250));
        widget.service.exitApp();
        return;
      }
      setState(() => _actionBusy = false);
      if (_installMode == UpdateInstallMode.macosDiskImage) {
        setState(() {
          _installHint = result.status == InstallActionStatus.started
              ? '安装助手正在校验更新，请在弹窗中确认安装并重启。'
              : '已打开 DMG 安装包，请将 RengarMusic 拖入“应用程序”文件夹替换。';
        });
      } else if (widget.checkResult.platform == UpdatePlatform.android) {
        setState(() => _installHint = '已提交系统安装。如有提示请确认，更新后若未自动打开，请从桌面启动。');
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
        widget.onMessage(error.message);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _actionBusy = false;
        _errorMessage = '无法启动安装更新，请重试';
        widget.onMessage(_errorMessage!);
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
        widget.onMessage(error.message);
      });
    }
  }

  Future<void> _openReleasePage() async {
    try {
      await widget.service.openUrl(_release.htmlUrl);
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      widget.onMessage(error.message);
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
    _UpdateDialogPhase.failed => '更新 ${_release.displayVersion}',
  };

  String _completedDescription() {
    if (_installHint != null) return _installHint!;
    return switch (_installMode) {
      UpdateInstallMode.directInstall
          when widget.checkResult.platform == UpdatePlatform.windows =>
        '更新将中断播放并退出应用，安装完成后自动重新打开。',
      UpdateInstallMode.directInstall =>
        '更新会中断播放。首次安装需允许此来源，授权后自动继续。系统可能要求确认安装。',
      UpdateInstallMode.iosSigningTool =>
        'IPA 安装包已下载，点击“使用签名工具打开”可自行选择签名工具或应用打开。',
      UpdateInstallMode.macosDiskImage =>
        '安装助手会校验更新，确认后自动退出并重启应用。若无法安装，可在访达中打开 DMG 手动替换。',
      UpdateInstallMode.revealFile => '更新包已下载，请打开文件所在目录手动安装。',
      UpdateInstallMode.openReleasePage => '当前平台暂无自动安装包，请前往 GitHub 发布页下载。',
    };
  }

  String _primaryButtonLabel() => switch (_installMode) {
    UpdateInstallMode.directInstall
        when widget.checkResult.platform == UpdatePlatform.windows =>
      '安装并重启',
    UpdateInstallMode.directInstall => '安装更新',
    UpdateInstallMode.iosSigningTool => '使用签名工具打开',
    UpdateInstallMode.macosDiskImage => '启动安装助手',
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
            Icon(SolarIconsOutline.unread, size: 44, color: scheme.primary),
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
            Icon(SolarIconsOutline.dangerCircle, size: 44, color: scheme.error),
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
            child: notes.isEmpty
                ? Text(
                    '本次发布未提供更新日志。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      height: 1.5,
                      color: theme.colorScheme.onSurface,
                    ),
                  )
                : _ReleaseNotesMarkdown(notes: notes),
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
            GlassButton.ghost(
              onPressed: () => Navigator.of(context).pop(),
              label: const Text('暂不更新'),
            ),
            GlassButton.secondary(
              onPressed: _copyReleaseUrl,
              label: const Text('复制链接'),
            ),
            GlassButton.primary(
              onPressed: _openReleasePage,
              label: const Text('前往发布页'),
            ),
          ];
        }
        return [
          GlassButton.ghost(
            onPressed: () => Navigator.of(context).pop(),
            label: const Text('暂不更新'),
          ),
          GlassButton.primary(
            key: const ValueKey('confirm_update_button'),
            onPressed: _startDownload,
            label: const Text('立即更新'),
          ),
        ];
      case _UpdateDialogPhase.downloading:
        return [
          GlassButton.secondary(
            onPressed: _cancelAndClose,
            label: const Text('取消'),
          ),
        ];
      case _UpdateDialogPhase.failed:
        return [
          GlassButton.ghost(
            onPressed: () => Navigator.of(context).pop(),
            label: const Text('关闭'),
          ),
          GlassButton.secondary(
            onPressed: _openReleasePage,
            label: const Text('前往发布页'),
          ),
          RetryRefreshButton.compact(
            tooltip: '重新下载',
            onPressed: _startDownload,
          ),
        ];
      case _UpdateDialogPhase.completed:
        return [
          GlassButton.ghost(
            onPressed: _actionBusy ? null : () => Navigator.of(context).pop(),
            label: Text(
              _installMode == UpdateInstallMode.directInstall ? '稍后' : '关闭',
            ),
          ),
          if (widget.checkResult.platform == UpdatePlatform.android)
            GlassButton.secondary(
              onPressed: _actionBusy ? null : _openReleasePage,
              label: const Text('前往发布页'),
            ),
          if (_installMode == UpdateInstallMode.macosDiskImage ||
              widget.checkResult.platform == UpdatePlatform.windows)
            GlassButton.secondary(
              onPressed: _actionBusy ? null : _revealDownloadedFile,
              label: Text(
                widget.checkResult.platform == UpdatePlatform.windows
                    ? '打开文件位置'
                    : '在访达中显示',
              ),
            ),
          GlassButton.primary(
            key: const ValueKey('update_install_button'),
            onPressed: _actionBusy ? null : _handlePrimaryInstall,
            label: Text(_primaryButtonLabel()),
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
      canPop: !_actionBusy && _phase != _UpdateDialogPhase.downloading,
      child: GlassAlertDialog(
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
              ],
              if (_phase == _UpdateDialogPhase.failed) ...[
                const SizedBox(height: 8),
                Center(child: _buildCircularIndicator(theme)),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        actions: _buildActions(),
      ),
    );
  }
}

class _ReleaseNotesMarkdown extends StatelessWidget {
  const _ReleaseNotesMarkdown({required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
      height: 1.5,
      color: theme.colorScheme.onSurface,
    );
    final lines = notes
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    final blocks = <Widget>[];

    for (var index = 0; index < lines.length;) {
      final line = lines[index];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        index++;
        continue;
      }

      final fence = RegExp(r'^\s*(```+|~~~+)').firstMatch(line);
      if (fence != null) {
        final marker = fence.group(1)!;
        final codeLines = <String>[];
        index++;
        while (index < lines.length &&
            !lines[index].trimLeft().startsWith(marker)) {
          codeLines.add(lines[index]);
          index++;
        }
        if (index < lines.length) index++;
        blocks.add(_buildCodeBlock(codeLines.join('\n'), theme, baseStyle));
        continue;
      }

      final heading = RegExp(r'^(#{1,6})\s+(.+?)\s*#*\s*$').firstMatch(trimmed);
      if (heading != null) {
        final level = heading.group(1)!.length;
        final headingStyle = _headingStyle(level, theme, baseStyle);
        blocks.add(_buildInlineText(heading.group(2)!, headingStyle, theme));
        index++;
        continue;
      }

      if (RegExp(r'^(?:[-*_]\s*){3,}$').hasMatch(trimmed)) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Divider(height: 1, color: theme.colorScheme.outlineVariant),
          ),
        );
        index++;
        continue;
      }

      final listItem = _listItemPattern.firstMatch(line);
      if (listItem != null) {
        final indent = listItem.group(1)!.replaceAll('\t', '  ').length;
        final marker = listItem.group(2)!;
        blocks.add(
          Padding(
            padding: EdgeInsets.only(
              left: (indent * 8).clamp(0, 48).toDouble(),
              bottom: 3,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: marker.endsWith('.') || marker.endsWith(')') ? 24 : 14,
                  child: Text(
                    RegExp(r'^\d').hasMatch(marker) ? marker : '•',
                    style: baseStyle,
                  ),
                ),
                Expanded(
                  child: _buildInlineText(listItem.group(3)!, baseStyle, theme),
                ),
              ],
            ),
          ),
        );
        index++;
        continue;
      }

      if (trimmed.startsWith('>')) {
        final quoteLines = <String>[];
        while (index < lines.length &&
            lines[index].trimLeft().startsWith('>')) {
          quoteLines.add(lines[index].trimLeft().substring(1).trimLeft());
          index++;
        }
        blocks.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 3,
                height: 22,
                margin: const EdgeInsets.only(right: 8, top: 3),
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: _buildInlineText(
                  quoteLines.join(' '),
                  baseStyle.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  theme,
                ),
              ),
            ],
          ),
        );
        continue;
      }

      final paragraph = <String>[trimmed];
      index++;
      while (index < lines.length &&
          lines[index].trim().isNotEmpty &&
          !_startsMarkdownBlock(lines[index])) {
        paragraph.add(lines[index].trim());
        index++;
      }
      blocks.add(_buildInlineText(paragraph.join(' '), baseStyle, theme));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < blocks.length; index++) ...[
          if (index > 0) const SizedBox(height: 7),
          blocks[index],
        ],
      ],
    );
  }

  static final _listItemPattern = RegExp(r'^(\s*)([-+*]|\d+[.)])\s+(.+?)\s*$');

  bool _startsMarkdownBlock(String line) {
    final trimmed = line.trimLeft();
    return RegExp(r'^(#{1,6})\s+').hasMatch(trimmed) ||
        RegExp(r'^(```+|~~~+)').hasMatch(trimmed) ||
        _listItemPattern.hasMatch(line) ||
        trimmed.startsWith('>') ||
        RegExp(r'^(?:[-*_]\s*){3,}$').hasMatch(trimmed);
  }

  Widget _buildInlineText(String text, TextStyle style, ThemeData theme) {
    final pattern = RegExp(
      r'(\*\*[^*]+\*\*|__[^_]+__|\*[^*]+\*|_[^_]+_|`[^`]+`|\[([^\]]+)\]\(([^)]+)\))',
    );
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > offset) {
        spans.add(TextSpan(text: text.substring(offset, match.start)));
      }
      final token = match.group(0)!;
      final String content;
      final TextStyle tokenStyle;
      if (token.startsWith('**') || token.startsWith('__')) {
        content = token.substring(2, token.length - 2);
        tokenStyle = style.copyWith(fontWeight: FontWeight.bold);
      } else if (token.startsWith('`')) {
        content = token.substring(1, token.length - 1);
        tokenStyle = style.copyWith(
          fontFamily: 'monospace',
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        );
      } else if (token.startsWith('[')) {
        content = match.group(2)!;
        tokenStyle = style.copyWith(
          color: theme.colorScheme.primary,
          decoration: TextDecoration.underline,
        );
      } else {
        content = token.substring(1, token.length - 1);
        tokenStyle = style.copyWith(fontStyle: FontStyle.italic);
      }
      spans.add(TextSpan(text: content, style: tokenStyle));
      offset = match.end;
    }
    if (offset < text.length) spans.add(TextSpan(text: text.substring(offset)));
    return Text.rich(TextSpan(children: spans), style: style);
  }

  Widget _buildCodeBlock(String code, ThemeData theme, TextStyle style) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(code, style: style.copyWith(fontFamily: 'monospace')),
      );

  TextStyle _headingStyle(int level, ThemeData theme, TextStyle fallback) {
    final style = switch (level) {
      1 => theme.textTheme.titleLarge,
      2 => theme.textTheme.titleMedium,
      3 => theme.textTheme.titleSmall,
      _ => theme.textTheme.bodyMedium,
    };
    return (style ?? fallback).copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
  }
}
