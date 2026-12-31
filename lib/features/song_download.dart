import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/sheet_header.dart';

/// Shows the shared download quality picker for the requested song.
Future<void> showSongDownload(
  BuildContext context,
  MusicController music,
  Song song,
) async {
  void showDownloadMessage(String message, {bool showView = false}) {
    final navigator = Navigator.of(context);
    final controller = music;
    void viewDownloads() {
      if (navigator.mounted) {
        openDownloadManagement(navigator.context, controller);
      }
    }

    final notifications = GlobalNotifications.maybeOf(context);
    if (notifications != null) {
      notifications.showMessage(
        message,
        bottom: true,
        actionLabel: showView ? '查看' : null,
        onAction: showView ? viewDownloads : null,
      );
    } else {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(message),
          action: showView
              ? SnackBarAction(label: '查看', onPressed: viewDownloads)
              : null,
        ),
      );
    }
  }

  if (!music.canResolveSong(song)) {
    showDownloadMessage('下载插件未配置');
    return;
  }
  final resolvedSource = music.playbackSourceFor(song);
  if (music.isDataSource(song.sourceId) && resolvedSource != null) {
    song = song.withPlaybackSource(resolvedSource.id);
  }
  final options = music.downloadQualitiesForSong(song);
  if (options.noMatch) {
    showDownloadMessage('该音源与歌曲没有匹配的音质');
    return;
  }
  final loading = music.downloads.load().catchError((
    Object error,
    StackTrace stack,
  ) {
    AppErrors.report(error, fallback: '读取下载任务失败');
    Error.throwWithStackTrace(error, stack);
  });
  final notifications = GlobalNotifications.maybeOf(context);
  if (notifications?.atBottom == true && notifications?.inProgress == false) {
    notifications?.clear();
  }
  final qualities = options.qualities;
  String? selected = qualities.contains(options.preferred)
      ? options.preferred
      : qualities.firstOrNull;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    useSafeArea: true,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogBodyContext, setDialogState) => FutureBuilder<void>(
        future: loading,
        builder: (dialogBodyContext, snapshot) => ListenableBuilder(
          listenable: music.downloads,
          builder: (dialogBodyContext, _) {
            String? status(String? quality) {
              final task = music.downloads.taskFor(song, quality);
              return switch (task?.status) {
                DownloadStatus.completed => '已下载',
                DownloadStatus.downloading => '下载中',
                DownloadStatus.failed => '未完成',
                DownloadStatus.missing => '未完成',
                null => null,
              };
            }

            Widget qualityOption(String? quality) {
              final task = music.downloads.taskFor(song, quality);
              final isSelected = quality == selected && task == null;
              return AppListRow(
                title: Text(
                  quality == null ? '默认音质' : music.qualityName(song, quality),
                ),
                subtitle: task == null ? null : Text(status(quality)!),
                selected: isSelected,
                trailing: task != null
                    ? GlassButton.ghost(
                        compact: true,
                        foregroundColor: Theme.of(
                          dialogBodyContext,
                        ).colorScheme.primary,
                        onPressed: () {
                          Navigator.pop(dialogContext, false);
                          if (context.mounted) {
                            openDownloadManagement(
                              context,
                              music,
                              focusTaskId: task.id,
                            );
                          }
                        },
                        label: const Text('查看'),
                      )
                    : isSelected
                    ? Icon(
                        SolarIconsOutline.unread,
                        size: 20,
                        color: Theme.of(dialogBodyContext).colorScheme.primary,
                      )
                    : null,
                onTap: task == null
                    ? () => setDialogState(() => selected = quality)
                    : null,
              );
            }

            return SheetBody(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHeader(title: '选择下载音质'),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (qualities.isEmpty)
                            qualityOption(null)
                          else
                            for (final quality in qualities)
                              qualityOption(quality),
                        ],
                      ),
                    ),
                  ),
                  if (snapshot.connectionState != ConnectionState.done)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text('正在读取下载任务…'),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        GlassButton.ghost(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          label: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        GlassButton.primary(
                          onPressed:
                              snapshot.connectionState ==
                                      ConnectionState.done &&
                                  !snapshot.hasError &&
                                  status(selected) == null
                              ? () => Navigator.pop(dialogContext, true)
                              : null,
                          label: const Text('下载'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    final added = await music.downloads.enqueue(song, selected);
    if (!context.mounted) return;
    showDownloadMessage(added ? '已添加到下载队列' : '该音质已在下载管理中', showView: added);
  } on DownloadDirectoryUnavailable {
    if (context.mounted) {
      showDownloadMessage('无法访问下载目录，请授予存储权限');
    }
  } catch (_) {
    if (context.mounted) {
      showDownloadMessage('添加下载任务失败');
    }
  }
}
