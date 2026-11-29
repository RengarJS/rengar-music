import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/lyrics_view.dart';

class MusicMiniPlayer extends StatelessWidget {
  const MusicMiniPlayer({super.key, required this.music});

  final MusicController music;

  Widget cover(BuildContext context, Song song, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(13),
    child: Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.primaryContainer,
      child: song.cover == null
          ? const Icon(Icons.music_note_rounded)
          : Image.network(
              song.cover!,
              headers: artworkRequestHeaders(song.cover!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Icon(Icons.music_note_rounded),
            ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (music.current == null) return const SizedBox.shrink();
    return InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        useSafeArea: false,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(),
        builder: (sheetContext) => MediaQuery(
          data: MediaQuery.of(sheetContext).copyWith(
            padding: MediaQueryData.fromView(View.of(context)).padding,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height,
            child: ListenableBuilder(
              listenable: music,
              builder: (context, _) => _PlayerSheet(music: music, cover: cover),
            ),
          ),
        ),
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            cover(context, music.current!, 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    music.current!.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    music.current!.artist,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            StreamBuilder<PlayerState>(
              stream: music.player.playerStateStream,
              builder: (_, snapshot) => IconButton(
                onPressed: music.togglePlayback,
                icon: Icon(
                  snapshot.data?.playing == true &&
                          snapshot.data?.processingState !=
                              ProcessingState.completed
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerSheet extends StatefulWidget {
  const _PlayerSheet({required this.music, required this.cover});

  final MusicController music;
  final Widget Function(BuildContext, Song, double) cover;

  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  final scrollController = ScrollController();
  Offset? dragStart;
  bool startedAtTop = false;

  MusicController get music => widget.music;

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      dragStart = event.position;
      startedAtTop =
          !scrollController.hasClients || scrollController.offset <= 0;
    },
    onPointerUp: (event) {
      final start = dragStart;
      dragStart = null;
      if (start == null || !startedAtTop) return;
      final delta = event.position - start;
      if (delta.dy > 90 && delta.dy > delta.dx.abs() * 1.5) {
        Navigator.of(context).pop();
      }
    },
    onPointerCancel: (_) => dragStart = null,
    child: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final coverSize = (constraints.maxHeight * 0.38).clamp(
                  100.0,
                  220.0,
                );
                final lyricsHeight = (constraints.maxHeight - coverSize - 180)
                    .clamp(100.0, 260.0);
                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(30, 8, 30, 0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Semantics(
                              label: '下滑关闭播放页',
                              child: Container(
                                key: const ValueKey('player_drag_indicator'),
                                width: 36,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: IconButton(
                                tooltip: '关闭播放页',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: widget.cover(
                            context,
                            music.current!,
                            coverSize,
                          ),
                        ),
                        const SizedBox(height: 25),
                        Text(
                          music.current!.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(music.current!.artist),
                        const SizedBox(height: 24),
                        Listener(
                          onPointerDown: (_) => startedAtTop = false,
                          child: SizedBox(
                            height: lyricsHeight,
                            child: music.lyricsLoading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : music.lyrics.isNotEmpty
                                ? LyricsView(
                                    key: ObjectKey(music.lyrics),
                                    player: music.player,
                                    lines: music.lyrics,
                                  )
                                : Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(music.lyricsError ?? '暂无歌词'),
                                        if (music.lyricsError == '获取歌词失败，请重试')
                                          TextButton(
                                            onPressed: music.loadLyrics,
                                            child: const Text('重试'),
                                          ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 0, 30, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StreamBuilder<Duration>(
                  stream: music.player.positionStream,
                  builder: (_, snapshot) {
                    final duration = music.player.duration ?? Duration.zero;
                    final position = snapshot.data ?? Duration.zero;
                    return Slider(
                      value: position.inMilliseconds.toDouble().clamp(
                        0,
                        duration.inMilliseconds.toDouble(),
                      ),
                      max: duration.inMilliseconds > 0
                          ? duration.inMilliseconds.toDouble()
                          : 1,
                      onChanged: (value) => music.player.seek(
                        Duration(milliseconds: value.round()),
                      ),
                    );
                  },
                ),
                if (music.playbackError != null) ...[
                  Text(
                    music.playbackError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        music.playQueueIndex(music.failedQueueIndex),
                    child: const Text('重试'),
                  ),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: '上一首',
                      onPressed:
                          music.queueIndex > 0 && music.resolvingSong == null
                          ? () => music.playQueueIndex(music.queueIndex - 1)
                          : null,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    const SizedBox(width: 20),
                    StreamBuilder<PlayerState>(
                      stream: music.player.playerStateStream,
                      builder: (_, snapshot) => IconButton.filled(
                        iconSize: 38,
                        onPressed: music.togglePlayback,
                        icon: Icon(
                          snapshot.data?.playing == true &&
                                  snapshot.data?.processingState !=
                                      ProcessingState.completed
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                    IconButton(
                      tooltip: '下一首',
                      onPressed:
                          music.queueIndex >= 0 &&
                              music.queueIndex < music.queue.length - 1 &&
                              music.resolvingSong == null
                          ? () => music.playQueueIndex(music.queueIndex + 1)
                          : null,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
                if (music.resolvingSong != null) ...[
                  const SizedBox(height: 12),
                  const Text('正在获取播放地址…'),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
