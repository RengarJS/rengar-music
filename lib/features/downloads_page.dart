import 'package:rengar_music/features/widgets/skeleton_pulse.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/settings_icon.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/local_playlists.dart' show sameSong;
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_add_animation.dart';
import 'package:rengar_music/features/recommendations.dart' show Artwork;
import 'package:rengar_music/features/song_item.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

void openDownloadManagement(
  BuildContext context,
  MusicController music, {
  String? focusTaskId,
}) {
  music.downloads.load();
  Navigator.of(context).push(
    desktopNavbarRoute(
      selectedTab: profileTab,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final device = ref.watch(deviceInfoProvider);
          final wideLayout = device.isPad || device.isPc;
          return MusicPageScaffold(
            music: music,
            wideLayout: wideLayout,
            appBar: musicAppBar(context, title: '下载管理'),
            body: SafeArea(
              child: WidePageContent(
                wideLayout: wideLayout,
                child: DownloadsView(music: music, focusTaskId: focusTaskId),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class DownloadsView extends ConsumerStatefulWidget {
  const DownloadsView({super.key, required this.music, this.focusTaskId});
  final MusicController music;
  final String? focusTaskId;

  @override
  ConsumerState<DownloadsView> createState() => _DownloadsViewState();
}

class _DownloadsViewState extends ConsumerState<DownloadsView> {
  final _scrollController = AutoScrollController(suggestedRowHeight: 92);
  bool _focusScheduled = false;

  Future<void> _changeDirectory({bool reset = false}) async {
    try {
      if (reset) {
        await widget.music.downloads.resetDirectory();
      } else {
        await widget.music.downloads.chooseDirectory();
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        AppErrors.report(Exception('无法设置下载目录，请重试'));
      }
    }
  }

  Future<void> _openDownloadDirectory() async {
    try {
      await widget.music.downloads.openDirectory();
    } catch (_) {
      if (mounted) {
        AppErrors.report(Exception('无法打开下载目录，请检查目录权限或系统文件管理器'));
      }
    }
  }

  @override
  void initState() {
    super.initState();
    // The user may delete files outside the app while it is running.
    unawaited(widget.music.downloads.verifyFiles());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _play(BuildContext rowContext, DownloadTask task) async {
    final music = widget.music;
    void animate() => animateSongToPlayer(
      rowContext,
      music,
      task.song,
      destination: SongFlightDestination.playback,
    );
    void onSongReady() {
      if (music.current != null && sameSong(music.current!, task.song)) {
        music.removeListener(onSongReady);
        if (rowContext.mounted) animate();
      }
    }

    if (music.current == null && music.resolvingSong == null) {
      music.addListener(onSongReady);
    } else {
      animate();
    }
    try {
      final played = await widget.music.playDownload(task);
      if (!played && mounted) {
        AppErrors.report(Exception('本地文件不存在，请重新下载'));
      }
    } on DownloadDirectoryUnavailable {
      if (mounted) {
        AppErrors.report(Exception('无法访问下载目录，请授予存储权限'));
      }
    } finally {
      music.removeListener(onSongReady);
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = ref.watch(deviceInfoProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            (device.isPc || device.isPad) && constraints.maxWidth >= 640;
        return ListenableBuilder(
          listenable: widget.music.downloads,
          builder: (context, _) {
            final tasks = widget.music.downloads.tasks;
            final focusIndex = tasks.indexWhere(
              (task) => task.id == widget.focusTaskId,
            );
            if (!_focusScheduled && focusIndex >= 0) {
              _focusScheduled = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !_scrollController.hasClients) return;
                final index = widget.music.downloads.tasks.indexWhere(
                  (task) => task.id == widget.focusTaskId,
                );
                if (index >= 0) {
                  _scrollController.scrollToIndex(
                    index,
                    preferPosition: AutoScrollPosition.begin,
                  );
                }
              });
            }
            final list = tasks.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.only(bottom: PlayerInset.of(context)),
                      child: const EmptyStateView(
                        icon: SolarIconsOutline.downloadMinimalistic,
                        title: '暂无下载任务',
                        subtitle: '下载喜欢的歌曲后，离线也能随时播放',
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(
                      12,
                      12,
                      12,
                      32 + PlayerInset.of(context),
                    ),
                    itemCount: tasks.length,
                    itemBuilder: (context, index) {
                      final task = tasks[index];
                      return AutoScrollTag(
                        key: ValueKey('download_task_${task.id}'),
                        controller: _scrollController,
                        index: index,
                        child: _DownloadTile(
                          columns: columns,
                          task: task,
                          qualityName: task.quality == null
                              ? '默认音质'
                              : widget.music.qualityName(
                                  task.song,
                                  task.quality,
                                ),
                          downloads: widget.music.downloads,
                          onPlay: (rowContext) => _play(rowContext, task),
                          onRetry: () => widget.music.downloads.retry(task),
                          onRemove: () => widget.music.downloads.remove(task),
                        ),
                      );
                    },
                  );
            if (!widget.music.downloads.canChangeDirectory) return list;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: FutureBuilder<String>(
                    future: widget.music.downloads.directoryLabel(),
                    builder: (context, snapshot) {
                      final dirLabel =
                          snapshot.data ??
                          (snapshot.hasError ? '无法读取下载目录' : '正在读取…');
                      final actionButtons = Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (widget.music.downloads.selectedDirectory != null)
                            GlassButton.ghost(
                              compact: true,
                              onPressed:
                                  widget.music.downloads.hasActiveDownloads
                                  ? null
                                  : () => _changeDirectory(reset: true),
                              label: const Text('恢复默认'),
                            ),
                          GlassButton.secondary(
                            compact: true,
                            onPressed: widget.music.downloads.hasActiveDownloads
                                ? null
                                : _changeDirectory,
                            label: const Text('更改'),
                          ),
                          GlassButton.ghost(
                            compact: true,
                            onPressed: _openDownloadDirectory,
                            label: const Text('查看'),
                          ),
                        ],
                      );
                      final stacked = constraints.maxWidth < 520;
                      return AppSection(
                        footer: '更改目录只影响之后的下载',
                        children: [
                          if (stacked)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                16,
                                14,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const SettingsIconBadge(
                                        icon: SolarIconsOutline.folder,
                                        size: 36,
                                        iconSize: 18,
                                        radius: 10,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '下载目录',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: context.silk.label,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              dirLabel,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: context.silk.label2,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  actionButtons,
                                ],
                              ),
                            )
                          else
                            AppListRow(
                              leading: const SettingsIconBadge(
                                icon: SolarIconsOutline.folder,
                                size: 38,
                                iconSize: 19,
                                radius: 11,
                              ),
                              title: const Text('下载目录'),
                              subtitle: Text(dirLabel),
                              trailing: actionButtons,
                            ),
                        ],
                      );
                    },
                  ),
                ),
                Expanded(child: list),
              ],
            );
          },
        );
      },
    );
  }
}

class _DownloadTile extends StatelessWidget {
  final bool columns;
  const _DownloadTile({
    required this.columns,
    required this.task,
    required this.qualityName,
    required this.downloads,
    required this.onPlay,
    required this.onRetry,
    required this.onRemove,
  });

  final DownloadTask task;
  final String qualityName;
  final DownloadManager downloads;
  final void Function(BuildContext) onPlay;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canPlay = task.status == DownloadStatus.completed;
    final missing = task.status == DownloadStatus.missing;
    final failed = task.status == DownloadStatus.failed;
    final progress = task.total == null || task.total! <= 0
        ? null
        : (task.received / task.total!).clamp(0.0, 1.0);
    final size =
        task.total ??
        (task.status == DownloadStatus.completed ||
                task.status == DownloadStatus.missing
            ? task.received
            : null);
    final sizeText = size != null && size > 0
        ? '${(size / (1024 * 1024)).toStringAsFixed(2)} MB'
        : null;
    final detail = switch (task.status) {
      DownloadStatus.downloading => [
        ?sizeText,
        progress == null ? '下载中' : '${(progress * 100).toStringAsFixed(0)}%',
      ].join(' · '),
      DownloadStatus.completed || DownloadStatus.missing => sizeText,
      DownloadStatus.failed => null,
    };

    final row = Stack(
      children: [
        MusicSongItem(
          tapIdentity: task.id,
          onTap: canPlay ? () => onPlay(context) : null,
          actions: [
            if (missing || failed)
              SongItemAction(
                label: missing ? '重新下载' : '重试下载',
                icon: SolarIconsOutline.refresh,
                onSelected: onRetry,
              ),
            SongItemAction(
              label: '删除下载',
              icon: SolarIconsOutline.trashBinMinimalistic,
              onSelected: onRemove,
            ),
          ],
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: columns ? 8 : 12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Opacity(
                    opacity: missing ? 0.55 : 1,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _DownloadArtwork(downloads: downloads, task: task),
                        const SizedBox(width: 12),
                        if (columns) ...[
                          Expanded(
                            flex: 3,
                            child: Text(
                              task.song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 2,
                            child: Text(
                              task.song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 88,
                            child: Center(
                              child: qualityName.isEmpty
                                  ? null
                                  : _DownloadTag(label: qualityName),
                            ),
                          ),
                          PlatformIcon(id: task.song.source, size: 16),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 144,
                            child: Text(
                              failed
                                  ? '下载失败'
                                  : missing
                                  ? '文件丢失'
                                  : detail ?? '已下载',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: failed || missing
                                    ? colors.error
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ] else
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        task.song.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (qualityName.isNotEmpty) ...[
                                      _DownloadTag(label: qualityName),
                                      const SizedBox(width: 6),
                                    ],
                                    PlatformIcon(
                                      id: task.song.source,
                                      size: 16,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        task.song.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    if (detail != null) ...[
                                      const SizedBox(width: 8),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 120,
                                        ),
                                        child: Tooltip(
                                          message: detail,
                                          child: Text(
                                            detail,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.end,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: failed
                                                      ? colors.error
                                                      : colors.onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (columns && !failed && !missing) const SizedBox(width: 46),
                if (failed || missing) ...[
                  const SizedBox(width: 6),
                  RetryRefreshButton.compact(
                    tooltip: missing ? '重新下载' : '重试下载',
                    onPressed: onRetry,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (task.status == DownloadStatus.downloading)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: LinearProgressIndicator(value: progress, minHeight: 3),
            ),
          ),
      ],
    );
    if (columns) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colors.outlineVariant.withValues(alpha: .4),
            ),
          ),
        ),
        child: row,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: GlassCard(radius: 15, child: row),
    );
  }
}

class _DownloadArtwork extends StatefulWidget {
  const _DownloadArtwork({required this.downloads, required this.task});

  final DownloadManager downloads;
  final DownloadTask task;

  @override
  State<_DownloadArtwork> createState() => _DownloadArtworkState();
}

class _DownloadArtworkState extends State<_DownloadArtwork> {
  late Future<File?> _cover;
  late DownloadStatus _status;

  void _load() {
    _status = widget.task.status;
    _cover = widget.downloads.coverFor(widget.task);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _DownloadArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.downloads != widget.downloads ||
        oldWidget.task.id != widget.task.id ||
        _status != widget.task.status) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 48,
    child: FutureBuilder<File?>(
      future: _cover,
      builder: (context, snapshot) =>
          snapshot.connectionState == ConnectionState.waiting
          ? ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: const SkeletonPulse(),
            )
          : Artwork(url: snapshot.data?.uri.toString(), radius: 9),
    ),
  );
}

class _DownloadTag extends StatelessWidget {
  const _DownloadTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(maxWidth: 76),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: .08)
            : Colors.black.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
