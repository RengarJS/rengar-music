import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music.dart';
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
  final _scrollController = AutoScrollController(suggestedRowHeight: 90);
  bool _focusScheduled = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          itemCount: tasks.length,
          itemBuilder: (context, index) {
            final task = tasks[index];
            final progress = task.total == null
                ? null
                : (task.received / task.total!).clamp(0.0, 1.0);
            final size =
                task.total ??
                (task.status == DownloadStatus.completed
                    ? task.received
                    : null);
            final sizeText = size != null && size > 0
                ? '${(size / (1024 * 1024)).toStringAsFixed(2)} MB'
                : null;
            final status = switch (task.status) {
              DownloadStatus.downloading =>
                progress == null
                    ? '下载中'
                    : '下载中 ${(progress * 100).toStringAsFixed(0)}%',
              DownloadStatus.completed => sizeText ?? '',
              DownloadStatus.failed => '下载失败',
            };
            return AutoScrollTag(
              key: ValueKey('download_task_${task.id}'),
              controller: _scrollController,
              index: index,
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: MusicSongItem(
                  actions: [
                    SongItemAction(
                      label: '删除下载',
                      icon: Icons.delete_outline_rounded,
                      onSelected: () => widget.music.downloads.remove(task),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 6,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    height: 24,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        task.song.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SizedBox(
                                    height: 32,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        task.song.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 4,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  SizedBox(
                                    height: 24,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        PlatformIcon(
                                          id: task.song.source,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: _DownloadTag(
                                            label: task.quality ?? '默认音质',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SizedBox(
                                    height: 32,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Flexible(
                                          child: Tooltip(
                                            message:
                                                task.status ==
                                                    DownloadStatus.failed
                                                ? (task.error ?? status)
                                                : status,
                                            child: Text(
                                              status,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.right,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        task.status ==
                                                            DownloadStatus
                                                                .failed
                                                        ? Theme.of(context)
                                                              .colorScheme
                                                              .error
                                                        : Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ),
                                        if (task.status ==
                                            DownloadStatus.failed)
                                          IconButton(
                                            tooltip: '重试下载',
                                            onPressed: () => widget
                                                .music
                                                .downloads
                                                .retry(task),
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                              size: 18,
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth: 32,
                                              minHeight: 32,
                                            ),
                                            padding: EdgeInsets.zero,
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (task.status != DownloadStatus.completed &&
                            sizeText != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            '文件大小：$sizeText',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                        if (task.status == DownloadStatus.downloading) ...[
                          const SizedBox(height: 10),
                          LinearProgressIndicator(value: progress),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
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
