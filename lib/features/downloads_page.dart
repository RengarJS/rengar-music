import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/quality_display.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

void openDownloadManagement(
  BuildContext context,
  MusicController music, {
  String? focusTaskId,
}) {
  music.downloads.load();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MusicPageScaffold(
        music: music,
        appBar: AppBar(title: const Text('下载管理')),
        body: SafeArea(
          child: DownloadsView(music: music, focusTaskId: focusTaskId),
        ),
      ),
    ),
  );
}

class DownloadsView extends StatefulWidget {
  const DownloadsView({super.key, required this.music, this.focusTaskId});
  final MusicController music;
  final String? focusTaskId;

  @override
  State<DownloadsView> createState() => _DownloadsViewState();
}

class _DownloadsViewState extends State<DownloadsView> {
  final _scrollController = AutoScrollController(suggestedRowHeight: 92);
  bool _focusScheduled = false;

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

  Future<void> _play(DownloadTask task) async {
    final played = await widget.music.playDownload(task);
    if (!played && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本地文件不存在，请重新下载')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.music.downloads,
      builder: (context, _) {
        final tasks = widget.music.downloads.tasks;
        if (tasks.isEmpty) {
          return const Center(child: Text('暂无下载任务'));
        }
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
        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          itemCount: tasks.length,
          itemBuilder: (context, index) {
            final task = tasks[index];
            return AutoScrollTag(
              key: ValueKey('download_task_${task.id}'),
              controller: _scrollController,
              index: index,
              child: _DownloadTile(
                task: task,
                onPlay: () => _play(task),
                onRetry: () => widget.music.downloads.retry(task),
                onRemove: () => widget.music.downloads.remove(task),
              ),
            );
          },
        );
      },
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({
    required this.task,
    required this.onPlay,
    required this.onRetry,
    required this.onRemove,
  });

  final DownloadTask task;
  final VoidCallback onPlay;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canPlay = task.status == DownloadStatus.completed;
    final missing = task.status == DownloadStatus.missing;
    final failed = task.status == DownloadStatus.failed;
    final progress = task.total == null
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
    final statusText = switch (task.status) {
      DownloadStatus.downloading =>
        progress == null
            ? '下载中'
            : '下载中 ${(progress * 100).toStringAsFixed(0)}%',
      DownloadStatus.completed => '双击播放',
      DownloadStatus.missing => '文件不存在，可重新下载',
      DownloadStatus.failed => task.error ?? '下载失败',
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: MusicSongItem(
        onDoubleTap: canPlay ? onPlay : null,
        actions: [
          if (missing || failed)
            SongItemAction(
              label: missing ? '重新下载' : '重试下载',
              icon: Icons.refresh_rounded,
              onSelected: onRetry,
            ),
          SongItemAction(
            label: '删除下载',
            icon: Icons.delete_outline_rounded,
            onSelected: onRemove,
          ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _LeadingIndicator(
                task: task,
                progress: progress,
                onPlay: canPlay ? onPlay : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Opacity(
                  opacity: missing ? 0.55 : 1,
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
                          PlatformIcon(id: task.song.source, size: 16),
                          const SizedBox(width: 6),
                          _DownloadTag(
                            label: task.quality == null
                                ? '默认音质'
                                : getQualityDisplayName(
                                    task.quality,
                                    platformId: task.song.source,
                                  ),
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
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (sizeText != null &&
                              task.status == DownloadStatus.completed) ...[
                            const SizedBox(width: 8),
                            Text(
                              sizeText,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      _StatusLine(
                        status: task.status,
                        text: statusText,
                        color: failed
                            ? colors.error
                            : canPlay
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      if (sizeText != null &&
                          task.status != DownloadStatus.completed) ...[
                        const SizedBox(height: 4),
                        Text(
                          '文件大小：$sizeText',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (task.status == DownloadStatus.downloading) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(value: progress, minHeight: 3),
                      ],
                    ],
                  ),
                ),
              ),
              if (missing || failed)
                IconButton(
                  tooltip: missing ? '重新下载' : '重试下载',
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeadingIndicator extends StatelessWidget {
  const _LeadingIndicator({
    required this.task,
    required this.progress,
    required this.onPlay,
  });

  final DownloadTask task;
  final double? progress;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 40,
      height: 40,
      child: switch (task.status) {
        DownloadStatus.completed => IconButton(
          onPressed: onPlay,
          tooltip: '播放本地文件',
          icon: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              color: colors.onPrimaryContainer,
              size: 22,
            ),
          ),
        ),
        DownloadStatus.downloading => Center(
          child: CircularProgressIndicator(value: progress, strokeWidth: 2.5),
        ),
        DownloadStatus.missing => Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.cloud_off_outlined,
            color: colors.onSurfaceVariant,
            size: 20,
          ),
        ),
        DownloadStatus.failed => Container(
          decoration: BoxDecoration(
            color: colors.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.error_outline_rounded,
            color: colors.onErrorContainer,
            size: 20,
          ),
        ),
      },
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.status,
    required this.text,
    required this.color,
  });

  final DownloadStatus status;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(_iconFor(status), size: 14, color: color),
      const SizedBox(width: 4),
      Expanded(
        child: Tooltip(
          message: text,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ),
    ],
  );

  IconData _iconFor(DownloadStatus status) => switch (status) {
    DownloadStatus.completed => Icons.check_circle_outline_rounded,
    DownloadStatus.downloading => Icons.arrow_downward_rounded,
    DownloadStatus.missing => Icons.cloud_off_outlined,
    DownloadStatus.failed => Icons.error_outline_rounded,
  };
}

class _DownloadTag extends StatelessWidget {
  const _DownloadTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSecondaryContainer),
    ),
  );
}
