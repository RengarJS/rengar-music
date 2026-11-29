import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';

String _modeLabel(PlaybackMode mode) => switch (mode) {
  PlaybackMode.sequential => '顺序播放',
  PlaybackMode.repeatAll => '列表循环',
  PlaybackMode.repeatOne => '单曲循环',
  PlaybackMode.shuffle => '随机播放',
  PlaybackMode.repeatCount => '设置次数',
};

IconData _modeIcon(PlaybackMode mode) => switch (mode) {
  PlaybackMode.sequential => Icons.repeat_rounded,
  PlaybackMode.repeatAll => Icons.repeat_rounded,
  PlaybackMode.repeatOne => Icons.repeat_one_rounded,
  PlaybackMode.shuffle => Icons.shuffle_rounded,
  PlaybackMode.repeatCount => Icons.repeat_one_rounded,
};

class PlaybackModeMenu extends StatelessWidget {
  const PlaybackModeMenu({
    super.key,
    required this.music,
    this.iconOnly = false,
  });

  final MusicController music;
  final bool iconOnly;

  Future<void> _setCount(BuildContext context) async {
    var input = '${music.playbackCount}';
    final count = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        String? error;
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: const Text('设置播放次数'),
            content: TextFormField(
              initialValue: input,
              onChanged: (value) => input = value,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '每首歌播放次数（2–999）',
                helperText: '达到次数后自动播放下一首',
                errorText: error,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () {
                  final value = int.tryParse(input.trim());
                  if (value == null || value < 2 || value > 999) {
                    setState(() => error = '请输入 2 到 999 之间的整数');
                    return;
                  }
                  Navigator.pop(dialogContext, value);
                },
                child: const Text('确定'),
              ),
            ],
          ),
        );
      },
    );
    if (count != null) music.setPlaybackCount(count);
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<PlaybackMode>(
    tooltip: iconOnly ? '播放方式' : '播放模式',
    initialValue: music.playbackMode,
    onSelected: (mode) {
      if (mode == PlaybackMode.repeatCount) {
        _setCount(context);
      } else {
        music.setPlaybackMode(mode);
      }
    },
    itemBuilder: (_) =>
        [
              PlaybackMode.shuffle,
              PlaybackMode.sequential,
              PlaybackMode.repeatOne,
              PlaybackMode.repeatCount,
            ]
            .map(
              (mode) =>
                  PopupMenuItem(value: mode, child: Text(_modeLabel(mode))),
            )
            .toList(),
    icon: iconOnly ? Icon(_modeIcon(music.playbackMode)) : null,
    child: iconOnly
        ? null
        : Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_modeIcon(music.playbackMode)),
                const SizedBox(width: 8),
                Text(
                  music.playbackMode == PlaybackMode.repeatCount
                      ? '播放 ${music.playbackCount} 次'
                      : _modeLabel(music.playbackMode),
                ),
              ],
            ),
          ),
  );
}

Future<void> showPlaybackQueue(
  BuildContext context,
  MusicController music, {
  int? initialIndex,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _QueueSheet(music: music, initialIndex: initialIndex),
);

class QueueSongActions extends StatelessWidget {
  const QueueSongActions({super.key, required this.music, required this.song});
  final MusicController music;
  final Song song;

  @override
  Widget build(BuildContext context) => PopupMenuButton<bool>(
    tooltip: '播放列表操作',
    onSelected: (next) {
      final existed = music.queue.any((item) => sameSong(item, song));
      final index = music.addToQueue(song, next: next);
      if (next && index == music.queueIndex) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('歌曲正在播放')));
        return;
      }
      if (existed && !next) {
        showPlaybackQueue(context, music, initialIndex: index);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(next ? '已设为下一首播放' : '已加入播放列表')));
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: false, child: Text('加入播放列表')),
      PopupMenuItem(value: true, child: Text('下一首播放')),
    ],
  );
}

class _QueueSheet extends StatefulWidget {
  const _QueueSheet({required this.music, this.initialIndex});
  final MusicController music;
  final int? initialIndex;
  @override
  State<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<_QueueSheet> {
  late final ScrollController scroll = ScrollController(
    initialScrollOffset: (widget.initialIndex ?? 0).clamp(0, 1 << 30) * 72.0,
  );
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .75,
    child: ListenableBuilder(
      listenable: widget.music,
      builder: (context, _) {
        final music = widget.music;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '播放列表 (${music.queue.length})',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: music.queue.isEmpty ? null : music.clearQueue,
                    child: const Text('清空'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [PlaybackModeMenu(music: music)]),
            ),
            if (music.queueLoadError != null)
              TextButton(
                onPressed: music.recoverQueueLoading,
                child: Text('${music.queueLoadError} · 重试'),
              ),
            if (music.playbackError != null && music.failedQueueIndex >= 0)
              TextButton(
                onPressed: music.retryPlayback,
                child: Text('${music.playbackError} · 重试'),
              ),
            if (music.queueLoading) const LinearProgressIndicator(),
            Expanded(
              child: music.queue.isEmpty
                  ? const Center(child: Text('播放列表为空'))
                  : ListView.builder(
                      controller: scroll,
                      itemCount: music.queue.length,
                      itemBuilder: (context, index) {
                        final song = music.queue[index];
                        final selected = index == music.queueIndex;
                        return ListTile(
                          selected: selected || index == widget.initialIndex,
                          leading: Icon(
                            selected
                                ? Icons.graphic_eq_rounded
                                : Icons.music_note_rounded,
                          ),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            tooltip: '从播放列表移除',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => music.removeQueueIndex(index),
                          ),
                          onTap: () => music.playQueueIndex(index),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    ),
  );
}
