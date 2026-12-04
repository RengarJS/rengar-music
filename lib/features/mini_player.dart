import 'dart:ui' show ImageFilter;
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/quality_display.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/lyrics_view.dart';
import 'package:rengar_music/features/record_artwork.dart';
import 'package:rengar_music/features/player_background.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_download.dart';
import 'package:rengar_music/features/queue_add_animation.dart';
import 'package:rengar_music/features/sheet_header.dart';

final playerSheetVisible = ValueNotifier<bool>(false);

String _formatPlaybackTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$remainder';
}

class _PlaybackProgress extends StatefulWidget {
  const _PlaybackProgress({super.key, required this.music});

  final MusicController music;
  AudioPlayer get player => music.player;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress> {
  late final positionStream = widget.player.positionStream;
  late final durationStream = widget.player.durationStream;
  late final bufferedPositionStream = widget.player.bufferedPositionStream;
  double? dragPosition;
  int seekGeneration = 0;

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration?>(
    stream: durationStream,
    initialData: widget.player.duration,
    builder: (context, durationSnapshot) {
      final duration =
          widget.music.playbackError == null &&
              widget.music.resolvingSong == null
          ? durationSnapshot.data ?? Duration.zero
          : Duration.zero;
      final durationMs = duration.inMilliseconds.clamp(0, 1 << 53).toDouble();
      return StreamBuilder<Duration>(
        stream: positionStream,
        initialData: widget.player.position,
        builder: (context, positionSnapshot) => StreamBuilder<Duration>(
          stream: bufferedPositionStream,
          initialData: widget.player.bufferedPosition,
          builder: (context, bufferedSnapshot) {
            final positionMs =
                (dragPosition ??
                        (positionSnapshot.data ?? Duration.zero).inMilliseconds
                            .toDouble())
                    .clamp(0.0, durationMs);
            final bufferedMs = (bufferedSnapshot.data ?? Duration.zero)
                .inMilliseconds
                .toDouble()
                .clamp(0.0, durationMs);
            return Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context)
                      .copyWith(showValueIndicator: ShowValueIndicator.onDrag),
                  child: Slider(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    value: positionMs,
                    label: _formatPlaybackTime(
                      Duration(milliseconds: positionMs.round()),
                    ),
                    secondaryTrackValue: bufferedMs,
                    max: durationMs > 0 ? durationMs : 1,
                    onChangeStart: durationMs > 0
                        ? (_) => seekGeneration++
                        : null,
                    onChanged: durationMs > 0
                        ? (value) => setState(() => dragPosition = value)
                        : null,
                    onChangeEnd: durationMs > 0
                        ? (value) async {
                            final generation = seekGeneration;
                            try {
                              await widget.player.seek(
                                Duration(milliseconds: value.round()),
                              );
                            } finally {
                              if (mounted && generation == seekGeneration) {
                                setState(() => dragPosition = null);
                              }
                            }
                          }
                        : null,
                  ),
                ),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatPlaybackTime(
                            Duration(milliseconds: positionMs.round()),
                          ),
                        ),
                        Text(_formatPlaybackTime(duration)),
                      ],
                    ),
                    if (widget.music.currentSongQuality != null)
                      _SongQualitySelector(music: widget.music),
                  ],
                ),
              ],
            );
          },
        ),
      );
    },
  );
}

class _SongQualitySelector extends StatelessWidget {
  const _SongQualitySelector({required this.music});

  final MusicController music;

  Future<void> _showMenu(BuildContext context) async {
    final song = music.current;
    final platformId = song?.source;
    final qualities = music.currentSongQualities;
    if (song == null || qualities.length < 2) {
      return;
    }
    final button = context.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final buttonRect =
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
    final availableHeight =
        (buttonRect.top - MediaQuery.paddingOf(context).top - 12).clamp(
          0.0,
          overlay.size.height,
        );
    final menuHeight = (qualities.length * kMinInteractiveDimension)
        .toDouble()
        .clamp(0.0, availableHeight);
    if (menuHeight <= 0) return;
    final menuWidth = 160.0.clamp(0.0, overlay.size.width - 16);
    final menuLeft = (buttonRect.center.dx - menuWidth / 2).clamp(
      8.0,
      overlay.size.width - menuWidth - 8,
    );
    final playerTheme = Theme.of(context);
    final route = RawDialogRoute<String>(
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final progress = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return Theme(
          data: playerTheme,
          child: Stack(
            children: [
              Positioned(
                left: menuLeft,
                top: buttonRect.top - menuHeight - 4,
                width: menuWidth,
                height: menuHeight,
                child: FadeTransition(
                  opacity: progress,
                  child: AnimatedBuilder(
                    animation: progress,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, 12 * (1 - progress.value)),
                      child: child,
                    ),
                    child: Material(
                      key: const ValueKey('song_quality_menu'),
                      color:
                          playerTheme.popupMenuTheme.color ??
                          playerTheme.colorScheme.surfaceContainer,
                      elevation: 3,
                      surfaceTintColor: Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.zero,
                        child: ListenableBuilder(
                          listenable: music,
                          builder: (context, _) => Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final quality in qualities)
                                Semantics(
                                  selected: quality == music.currentSongQuality,
                                  child: InkWell(
                                    onTap: () =>
                                        Navigator.of(dialogContext)
                                            .pop(quality),
                                    child: SizedBox(
                                      height: kMinInteractiveDimension,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                getQualityDisplayName(
                                                  quality,
                                                  platformId: platformId,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (quality ==
                                                music.currentSongQuality) ...[
                                              const SizedBox(width: 8),
                                              const Icon(
                                                Icons.check_rounded,
                                                size: 18,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    final selected = await Navigator.of(context).push(route);
    // The selector may disappear while the new quality loads. Wait until its
    // menu has left the overlay before rebuilding the player underneath it.
    await route.completed;
    if (!context.mounted ||
        selected == null ||
        music.current == null ||
        !sameSong(song, music.current!)) {
      return;
    }
    await music.selectSongQuality(selected);
  }

  @override
  Widget build(BuildContext context) {
    final quality = music.currentSongQuality!;
    final platformId = music.current?.source;
    final enabled = music.currentSongQualities.length > 1;
    final color = Theme.of(context).colorScheme.primary;
    return Builder(
      builder: (buttonContext) => Tooltip(
        message: '切换音质',
        child: InkWell(
          onTap: enabled ? () => _showMenu(buttonContext) : null,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 80),
                  child: Text(
                    getQualityDisplayName(quality, platformId: platformId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: color),
                  ),
                ),
                if (music.currentSongQualities.length > 1)
                  Icon(Icons.arrow_drop_up_rounded, size: 18, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.music, this.mini = false, this.song});

  final MusicController music;
  final bool mini;
  final Song? song;

  @override
  Widget build(BuildContext context) {
    final song = this.song ?? music.current!;
    final favorite = music.isFavorite(song);
    return IconButton(
      tooltip: mini
          ? (favorite ? '从我喜欢的音乐移除' : '添加到我喜欢的音乐')
          : (favorite ? '取消喜欢' : '喜欢'),
      icon: Icon(
        favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: favorite ? Colors.red : null,
      ),
      onPressed: () async {
        try {
          if (favorite) {
            await music.removeSongFromPlaylist(LocalPlaylist.favoritesId, song);
          } else {
            await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);
          }
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
          }
        }
      },
    );
  }
}

class _VolumeButton extends StatelessWidget {
  const _VolumeButton({required this.player});

  final AudioPlayer player;

  void _showVolumeControl(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    final buttonTopLeft = box.localToGlobal(Offset.zero);
    final buttonCenterX = buttonTopLeft.dx + box.size.width / 2;
    var volume = player.volume.clamp(0.0, 1.0);

    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      barrierLabel: '关闭音量调节',
      useSafeArea: false,
      builder: (dialogContext) => LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - 16).clamp(0.0, 224.0);
          final left = (buttonCenterX - width / 2).clamp(
            8.0,
            constraints.maxWidth - width - 8,
          );
          final top = (buttonTopLeft.dy - 68).clamp(
            8.0,
            constraints.maxHeight - 68,
          );
          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                width: width,
                child: Material(
                  key: const ValueKey('volume_popup'),
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  elevation: 4,
                  surfaceTintColor: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  child: StatefulBuilder(
                    builder: (context, setPopupState) => Row(
                      children: [
                        Expanded(
                          child: Slider(
                            key: const ValueKey('volume_slider'),
                            value: volume,
                            semanticFormatterCallback: (value) =>
                                '音量 ${(value * 100).round()}%',
                            onChanged: (value) async {
                              setPopupState(() => volume = value);
                              try {
                                await player.setVolume(value);
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('设置音量失败，请重试')),
                                  );
                                }
                              }
                            },
                          ),
                        ),
                        SizedBox(
                          width: 52,
                          child: Text(
                            '${(volume * 100).round()}%',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<double>(
    stream: player.volumeStream,
    initialData: player.volume,
    builder: (context, snapshot) => IconButton(
      tooltip: '调节音量',
      icon: Icon(
        (snapshot.data ?? player.volume) <= 0
            ? Icons.volume_off_rounded
            : Icons.volume_up_rounded,
      ),
      onPressed: () => _showVolumeControl(context),
    ),
  );
}

class _TrackSwipeDetector extends StatefulWidget {
  const _TrackSwipeDetector({required this.music, required this.child});

  final MusicController music;
  final Widget child;

  @override
  State<_TrackSwipeDetector> createState() => _TrackSwipeDetectorState();
}

class _TrackSwipeDetectorState extends State<_TrackSwipeDetector> {
  double _distance = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onHorizontalDragStart: (_) => _distance = 0,
    onHorizontalDragUpdate: (details) => _distance += details.primaryDelta ?? 0,
    onHorizontalDragEnd: (details) {
      final velocity = details.primaryVelocity ?? 0;
      if (_distance.abs() < 50 && velocity.abs() < 300) return;
      final direction = _distance.abs() >= 50 ? _distance : velocity;
      if (direction < 0) {
        widget.music.nextTrack();
      } else {
        widget.music.previousTrack();
      }
    },
    child: widget.child,
  );
}

class _SleepTimerCountdown extends StatelessWidget {
  const _SleepTimerCountdown({required this.end});

  final DateTime end;

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: Stream.periodic(const Duration(seconds: 1), (tick) => tick),
    builder: (context, _) {
      final milliseconds = end.difference(DateTime.now()).inMilliseconds;
      final seconds = ((milliseconds + 999) ~/ 1000).clamp(0, 1 << 31);
      final hours = seconds ~/ 3600;
      final minutes = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
      final remainder = (seconds % 60).toString().padLeft(2, '0');
      final value = hours > 0
          ? '${hours.toString().padLeft(2, '0')}:$minutes:$remainder'
          : '$minutes:$remainder';
      return Text(
        value,
        key: const ValueKey('sleep_timer_countdown'),
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
    },
  );
}

class _MiniPlayerCard extends StatelessWidget {
  const _MiniPlayerCard({required this.coverUrl, required this.children});

  final String? coverUrl;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: PlayerBackground(
        coverUrl: coverUrl,
        opacity: .78,
        adaptSystemUi: false,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: children),
        ),
      ),
    ),
  );
}

class MusicMiniPlayer extends StatelessWidget {
  const MusicMiniPlayer({
    super.key,
    required this.music,
    this.wideLayout = false,
  });

  final MusicController music;
  final bool wideLayout;

  Widget cover(BuildContext context, Song song, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(13),
    child: Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.primaryContainer,
      child: song.cover == null
          ? const Icon(Icons.music_note_rounded)
          : Image(
              image: artworkImageProvider(song.cover!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Icon(Icons.music_note_rounded),
            ),
    ),
  );
  Future<void> _openPlayer(BuildContext context) async {
    if (playerSheetVisible.value) return;
    playerSheetVisible.value = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        useSafeArea: false,
        constraints: const BoxConstraints(maxWidth: double.infinity),
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(),
        builder: (sheetContext) => Material(
          key: const ValueKey('player_page'),
          color: Theme.of(sheetContext).colorScheme.surface,
          child: MediaQuery(
            data: MediaQuery.of(sheetContext).copyWith(
              padding: MediaQueryData.fromView(View.of(context)).padding
                  .copyWith(
                    top: Platform.isMacOS
                        ? 28
                        : MediaQueryData.fromView(View.of(context)).padding.top,
                  ),
            ),
            child: SizedBox(
              width: double.infinity,
              height: MediaQuery.sizeOf(sheetContext).height,
              child: ListenableBuilder(
                listenable: music,
                builder: (context, _) => music.current == null
                    ? SafeArea(
                        child: Column(
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: IconButton(
                                tooltip: '关闭播放器',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                            ),
                            const Expanded(
                              child: Center(child: Text('播放列表为空或歌曲尚未开始播放')),
                            ),
                          ],
                        ),
                      )
                    : PlayerBackground(
                        coverUrl: music.current!.cover,
                        child: wideLayout
                            ? Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1200,
                                  ),
                                  child: _PlayerSheet(
                                    music: music,
                                    cover: cover,
                                    wideLayout: true,
                                  ),
                                ),
                              )
                            : _PlayerSheet(music: music, cover: cover),
                      ),
              ),
            ),
          ),
        ),
      );
    } finally {
      playerSheetVisible.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final resolvingSong = music.resolvingSong;
    if (resolvingSong != null) {
      return InkWell(
        onTap: () => _openPlayer(context),
        hoverColor: Colors.transparent,
        child: _MiniPlayerCard(
          coverUrl: resolvingSong.cover,
          children: [
            ClipOval(child: cover(context, resolvingSong, 46)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    resolvingSong.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    resolvingSong.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            _FavoriteButton(music: music, mini: true, song: resolvingSong),
            PlaybackAnimationTarget(
              key: const ValueKey('mini_playback_animation_target'),
              music: music,
              destination: SongFlightDestination.playback,
              child: const SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      semanticsLabel: 'Loading',
                    ),
                  ),
                ),
              ),
            ),
            PlaybackAnimationTarget(
              music: music,
              child: IconButton(
                tooltip: '播放列表',
                onPressed: () => showPlaybackQueue(context, music),
                icon: const Icon(Icons.queue_music_rounded),
              ),
            ),
          ],
        ),
      );
    }
    if (music.current == null) return const SizedBox.shrink();
    return _TrackSwipeDetector(
      music: music,
      child: InkWell(
        onTap: () => _openPlayer(context),
        hoverColor: Colors.transparent,
        child: _MiniPlayerCard(
          coverUrl: music.current!.cover,
          children: [
            RotatingArtwork(
              player: music.player,
              child: ClipOval(child: cover(context, music.current!, 46)),
            ),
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
                    music.pluginPlaybackError
                        ? music.current!.artist
                        : music.playbackError ?? music.current!.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            const _DesktopLyricsButton(),
            _FavoriteButton(music: music, mini: true),
            PlaybackAnimationTarget(
              key: const ValueKey('mini_playback_animation_target'),
              music: music,
              destination: SongFlightDestination.playback,
              child: StreamBuilder<PlayerState>(
                stream: music.player.playerStateStream,
                builder: (_, snapshot) {
                  final playing =
                      music.playbackError == null &&
                      snapshot.data?.playing == true &&
                      snapshot.data?.processingState !=
                          ProcessingState.completed;
                  return IconButton(
                    tooltip: playing ? '暂停' : '播放',
                    onPressed: music.togglePlayback,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                  );
                },
              ),
            ),
            PlaybackAnimationTarget(
              music: music,
              child: IconButton(
                tooltip: '播放列表',
                icon: const Icon(Icons.queue_music_rounded),
                onPressed: () => showPlaybackQueue(context, music),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopLyricsButton extends StatelessWidget {
  const _DesktopLyricsButton();

  @override
  Widget build(BuildContext context) {
    final lyrics = DesktopLyricsScope.maybeOf(context);
    if (lyrics == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: lyrics,
      builder: (context, _) => IconButton(
        tooltip: lyrics.visible ? '关闭桌面歌词' : '打开桌面歌词',
        onPressed: lyrics.toggle,
        isSelected: lyrics.visible,
        icon: _DesktopLyricsIcon(active: lyrics.visible),
      ),
    );
  }
}

class _DesktopLyricsIcon extends StatelessWidget {
  const _DesktopLyricsIcon({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      key: ValueKey(active ? 'desktop_lyrics_on' : 'desktop_lyrics_off'),
      size: const Size(24, 24),
      painter: _DesktopLyricsIconPainter(
        active: active,
        color: active
            ? Theme.of(context).colorScheme.primary
            : IconTheme.of(context).color ??
                  Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

class _DesktopLyricsIconPainter extends CustomPainter {
  const _DesktopLyricsIconPainter({required this.active, required this.color});

  final bool active;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    if (!active) canvas.saveLayer(bounds, Paint());
    final scale = size.shortestSide / 24;
    canvas.drawCircle(
      size.center(Offset.zero),
      10.2 * scale,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * scale,
    );
    // Keep the font's natural line metrics so CJK fallback glyphs stay centered.
    final text = TextPainter(
      text: TextSpan(
        text: '词',
        style: TextStyle(
          color: color,
          fontSize: 13.5 * scale,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    text.paint(
      canvas,
      Offset(
        (size.width - text.width) / 2 + .3 * scale,
        (size.height - text.height) / 2,
      ),
    );
    text.dispose();
    if (!active) {
      final start = Offset(size.width * .18, size.height * .18);
      final end = Offset(size.width * .82, size.height * .82);
      canvas.drawLine(
        start,
        end,
        Paint()
          ..blendMode = BlendMode.clear
          ..strokeWidth = 3.5 * scale
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = color
          ..strokeWidth = 1.6 * scale
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DesktopLyricsIconPainter oldDelegate) =>
      active != oldDelegate.active || color != oldDelegate.color;
}

class _PlayerMoreRow extends StatelessWidget {
  const _PlayerMoreRow({
    required this.icon,
    required this.title,
    required this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 64,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: 16),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.bodyLarge),
            ),
            trailing,
          ],
        ),
      ),
    ),
  );
}

enum _PlayerAction { fetchLyrics, sleepTimer }

class _PlayerSheet extends StatefulWidget {
  const _PlayerSheet({
    required this.music,
    required this.cover,
    this.wideLayout = false,
  });

  final MusicController music;
  final bool wideLayout;
  final Widget Function(BuildContext, Song, double) cover;

  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  final scrollController = ScrollController();
  Offset? dragStart;
  bool startedAtTop = false;
  int? lyricsPointer;
  bool lyricsExpanded = false;

  void setLyricsExpanded(bool expanded) {
    if (lyricsExpanded == expanded) return;
    setState(() => lyricsExpanded = expanded);
    if (scrollController.hasClients) scrollController.jumpTo(0);
  }

  MusicController get music => widget.music;

  Future<void> showMoreActions() async {
    final action = await showModalBottomSheet<_PlayerAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .8,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHeader(title: '更多'),
                _PlayerMoreRow(
                  icon: Icons.speed_rounded,
                  title: '倍速播放',
                  trailing: StreamBuilder<double>(
                    stream: music.player.speedStream,
                    initialData: music.player.speed,
                    builder: (context, snapshot) {
                      final current = snapshot.data ?? 1.0;
                      final speeds = [
                        0.25,
                        0.5,
                        0.75,
                        1.0,
                        1.25,
                        1.5,
                        1.75,
                        2.0,
                      ];
                      if (!speeds.contains(current)) {
                        speeds.add(current);
                        speeds.sort();
                      }
                      return DropdownButtonHideUnderline(
                        child: DropdownButton<double>(
                          value: current,
                          isDense: true,
                          items: [
                            for (final speed in speeds)
                              DropdownMenuItem(
                                value: speed,
                                child: Text('${speed}x'),
                              ),
                          ],
                          onChanged: (speed) async {
                            if (speed == null) return;
                            try {
                              await music.player.setSpeed(speed);
                            } catch (_) {
                              if (sheetContext.mounted) {
                                ScaffoldMessenger.of(sheetContext).showSnackBar(
                                  const SnackBar(content: Text('设置倍速失败，请重试')),
                                );
                              }
                            }
                          },
                        ),
                      );
                    },
                  ),
                ),
                ListenableBuilder(
                  listenable: music,
                  builder: (context, _) => _PlayerMoreRow(
                    icon: Icons.lyrics_outlined,
                    title: '歌词时间调整',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '歌词慢 0.1 秒',
                          onPressed: () => music.adjustLyricsOffset(-1),
                          icon: const Icon(Icons.remove),
                        ),
                        Text(
                          '${(music.lyricsOffsetTenths / 10).toStringAsFixed(1)} 秒',
                        ),
                        IconButton(
                          tooltip: '歌词快 0.1 秒',
                          onPressed: () => music.adjustLyricsOffset(1),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                  ),
                ),
                _PlayerMoreRow(
                  icon: Icons.sync_rounded,
                  title: '拉取歌词',
                  trailing: const SizedBox.shrink(),
                  onTap: () =>
                      Navigator.pop(sheetContext, _PlayerAction.fetchLyrics),
                ),
                _PlayerMoreRow(
                  icon: Icons.pause_rounded,
                  title: '定时暂停',
                  trailing: ListenableBuilder(
                    listenable: music,
                    builder: (context, _) => music.sleepTimerEnd == null
                        ? const Text('未设置')
                        : _SleepTimerCountdown(end: music.sleepTimerEnd!),
                  ),
                  onTap: () =>
                      Navigator.pop(sheetContext, _PlayerAction.sleepTimer),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _PlayerAction.fetchLyrics:
        await music.loadLyrics(forceRefresh: true);
      case _PlayerAction.sleepTimer:
        await showSleepTimer();
      case null:
        break;
    }
  }

  Future<void> showSleepTimer() async {
    final selection = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListenableBuilder(
              listenable: music,
              builder: (context, _) => SheetHeader(
                title: '定时暂停',
                trailing: music.sleepTimerEnd == null
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SleepTimerCountdown(end: music.sleepTimerEnd!),
                          TextButton(
                            onPressed: () => Navigator.pop(sheetContext, -1),
                            child: const Text('取消定时'),
                          ),
                        ],
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final minutes in [10, 20, 30, 60, 90, 120])
                    ActionChip(
                      label: Text('$minutes 分钟'),
                      onPressed: () => Navigator.pop(sheetContext, minutes),
                    ),
                  ActionChip(
                    label: const Text('自定义'),
                    onPressed: () => Navigator.pop(sheetContext, 0),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || selection == null) return;
    if (selection == -1) {
      music.cancelSleepTimer();
      return;
    }
    final minutes = selection == 0 ? await _customSleepMinutes() : selection;
    if (!mounted || minutes == null) return;
    music.setSleepTimer(Duration(minutes: minutes));
  }

  Future<int?> _customSleepMinutes() {
    var input = '';
    String? error;
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('自定义定时暂停'),
          content: TextFormField(
            autofocus: true,
            keyboardType: TextInputType.number,
            onChanged: (value) => input = value,
            decoration: InputDecoration(
              labelText: '分钟（1–1440）',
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
                final minutes = int.tryParse(input.trim());
                if (minutes == null || minutes < 1 || minutes > 1440) {
                  setState(() => error = '请输入 1 到 1440 之间的整数');
                  return;
                }
                Navigator.pop(dialogContext, minutes);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  Widget buildWideContent(BoxConstraints constraints) {
    final coverSize = ((constraints.maxWidth - 100) / 2)
        .clamp(100.0, 330.0)
        .clamp(100.0, (constraints.maxHeight - 180).clamp(100.0, 330.0));
    final lyricsHeight = (constraints.maxHeight - 84).clamp(160.0, 500.0);
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(30, 8, 30, 16),
      child: Column(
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
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: '关闭播放页',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ),
            ],
          ),
          Row(
            key: const ValueKey('wide_player_content'),
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      key: const ValueKey('player_cover'),
                      width: coverSize,
                      height: coverSize,
                      child: RecordArtwork(
                        key: const ValueKey('record_artwork'),
                        player: music.player,
                        artwork: widget.cover(
                          context,
                          music.current!,
                          coverSize,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      music.current!.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      music.current!.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                child: Listener(
                  onPointerDown: (event) => lyricsPointer = event.pointer,
                  child: SizedBox(
                    key: const ValueKey('player_lyrics_area'),
                    height: lyricsHeight,
                    child: music.lyricsLoading
                        ? const Center(child: CircularProgressIndicator())
                        : music.lyrics.isNotEmpty
                        ? LyricsView(
                            key: ObjectKey(music.lyrics),
                            player: music.player,
                            lines: music.lyrics,
                            offset: music.lyricsOffset,
                          )
                        : music.lyricsError == null ||
                              music.lyricsError == '暂无歌词' ||
                              music.lyricsError == '该音源暂不支持歌词'
                        ? Center(child: Text(music.lyricsError ?? '暂无歌词'))
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      dragStart = event.position;
      startedAtTop =
          event.pointer != lyricsPointer &&
          (!scrollController.hasClients || scrollController.offset <= 0);
      lyricsPointer = null;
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
                if (widget.wideLayout &&
                    constraints.maxWidth >= 800 &&
                    constraints.maxHeight >= 300) {
                  return buildWideContent(constraints);
                }
                final maxCoverSize = (constraints.maxWidth - 60).clamp(
                  100.0,
                  330.0,
                );
                final coverSize = (constraints.maxHeight - 248).clamp(
                  100.0,
                  maxCoverSize,
                );
                final lyricsHeight = lyricsExpanded
                    ? (constraints.maxHeight - 148).clamp(
                        100.0,
                        double.infinity,
                      )
                    : 82.0;
                final headerWidth = constraints.maxWidth - 60;
                return SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(30, 8, 30, 0),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: (constraints.maxHeight - 8).clamp(
                          0.0,
                          double.infinity,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeInOutCubic,
                            height: lyricsExpanded ? 72 : coverSize + 120,
                            child: Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                AnimatedPositioned(
                                  key: const ValueKey('player_cover'),
                                  duration: const Duration(milliseconds: 320),
                                  curve: Curves.easeInOutCubic,
                                  top: lyricsExpanded ? 4 : 16,
                                  left: lyricsExpanded
                                      ? 0
                                      : (headerWidth - coverSize) / 2,
                                  width: lyricsExpanded ? 56 : coverSize,
                                  height: lyricsExpanded ? 56 : coverSize,
                                  child: GestureDetector(
                                    onTap: lyricsExpanded
                                        ? () => setLyricsExpanded(false)
                                        : null,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 250,
                                      ),
                                      child: lyricsExpanded
                                          ? LayoutBuilder(
                                              key: const ValueKey(
                                                'compact_cover',
                                              ),
                                              builder: (context, box) =>
                                                  widget.cover(
                                                    context,
                                                    music.current!,
                                                    box.maxWidth,
                                                  ),
                                            )
                                          : RecordArtwork(
                                              key: const ValueKey(
                                                'record_artwork',
                                              ),
                                              player: music.player,
                                              artwork: widget.cover(
                                                context,
                                                music.current!,
                                                coverSize,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                                AnimatedPositioned(
                                  duration: const Duration(milliseconds: 320),
                                  curve: Curves.easeInOutCubic,
                                  top: lyricsExpanded ? 4 : coverSize + 41,
                                  left: lyricsExpanded ? 68 : 0,
                                  right: 0,
                                  child: GestureDetector(
                                    onTap: lyricsExpanded
                                        ? () => setLyricsExpanded(false)
                                        : null,
                                    child: lyricsExpanded
                                        ? SizedBox(
                                            height: 56,
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        music.current!.title,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: Theme.of(context)
                                                            .textTheme
                                                            .bodyLarge!
                                                            .copyWith(
                                                              fontSize: 16,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                            ),
                                                      ),
                                                      Text(
                                                        music.current!.artist,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: '收起歌词',
                                                  onPressed: () =>
                                                      setLyricsExpanded(false),
                                                  icon: const Icon(
                                                    Icons
                                                        .close_fullscreen_rounded,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          )
                                        : Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: AnimatedDefaultTextStyle(
                                                      duration: const Duration(
                                                        milliseconds: 320,
                                                      ),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodyLarge!
                                                          .copyWith(
                                                            fontSize:
                                                                lyricsExpanded
                                                                ? 16
                                                                : 25,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                      child: Text(
                                                        music.current!.title,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        textAlign:
                                                            TextAlign.start,
                                                      ),
                                                    ),
                                                  ),
                                                  IconButton(
                                                    tooltip: '展开歌词',
                                                    onPressed: () =>
                                                        setLyricsExpanded(true),
                                                    icon: const Icon(
                                                      Icons
                                                          .open_in_full_rounded,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              Text(
                                                music.current!.artist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Listener(
                            onPointerDown: (event) =>
                                lyricsPointer = event.pointer,
                            child: AnimatedContainer(
                              key: const ValueKey('player_lyrics_area'),
                              duration: const Duration(milliseconds: 320),
                              curve: Curves.easeInOutCubic,
                              height: lyricsHeight,
                              child: music.lyricsLoading
                                  ? const Center(
                                      child: CircularProgressIndicator(),
                                    )
                                  : music.lyrics.isNotEmpty
                                  ? lyricsExpanded
                                        ? LyricsView(
                                            key: ObjectKey(music.lyrics),
                                            player: music.player,
                                            lines: music.lyrics,
                                            offset: music.lyricsOffset,
                                          )
                                        : Semantics(
                                            button: true,
                                            label: '展开歌词',
                                            child: GestureDetector(
                                              key: const ValueKey(
                                                'expand_lyrics',
                                              ),
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () =>
                                                  setLyricsExpanded(true),
                                              child: SizedBox(
                                                width: double.infinity,
                                                child: LyricsPreview(
                                                  player: music.player,
                                                  lines: music.lyrics,
                                                  offset: music.lyricsOffset,
                                                ),
                                              ),
                                            ),
                                          )
                                  : music.lyricsError == null ||
                                        music.lyricsError == '暂无歌词' ||
                                        music.lyricsError == '该音源暂不支持歌词'
                                  ? Center(
                                      child: Text(music.lyricsError ?? '暂无歌词'),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(30, 0, 30, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PlaybackProgress(
                      key: ObjectKey(music.current),
                      music: music,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _FavoriteButton(music: music),
                        IconButton(
                          tooltip: '下载',
                          onPressed: () =>
                              showSongDownload(context, music, music.current!),
                          icon: const Icon(Icons.download_rounded),
                        ),
                        _VolumeButton(player: music.player),
                        IconButton(
                          tooltip: '添加到歌单',
                          onPressed: () => choosePlaylistForSong(
                            context,
                            music,
                            music.current!,
                          ),
                          icon: const Icon(Icons.playlist_add_rounded),
                        ),
                        if (DesktopLyricsScope.maybeOf(context) != null)
                          const _DesktopLyricsButton(),
                        IconButton(
                          tooltip: '更多',
                          icon: const Icon(Icons.more_vert_rounded),
                          onPressed: showMoreActions,
                        ),
                      ],
                    ),
                    if (music.playbackError != null &&
                        !music.pluginPlaybackError)
                      Text(
                        music.playbackError!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        PlaybackModeMenu(
                          music: music,
                          iconOnly: true,
                          iconSize: 30,
                        ),
                        IconButton(
                          tooltip: '上一首',
                          iconSize: 30,
                          onPressed: music.canSkipTracks
                              ? music.previousTrack
                              : null,
                          icon: const Icon(Icons.skip_previous_rounded),
                        ),
                        StreamBuilder<PlayerState>(
                          stream: music.player.playerStateStream,
                          builder: (_, snapshot) => IconButton.filled(
                            key: const ValueKey('player_playback_button'),
                            iconSize: 38,
                            onPressed: music.resolvingSong == null
                                ? music.togglePlayback
                                : null,
                            icon: music.resolvingSong != null
                                ? SizedBox(
                                    width: 38,
                                    height: 38,
                                    child: Center(
                                      child: SizedBox(
                                        width: 26,
                                        height: 26,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                          semanticsLabel: 'Loading',
                                        ),
                                      ),
                                    ),
                                  )
                                : Icon(
                                    music.playbackError == null &&
                                            snapshot.data?.playing == true &&
                                            snapshot.data?.processingState !=
                                                ProcessingState.completed
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimary,
                                  ),
                          ),
                        ),
                        IconButton(
                          tooltip: '下一首',
                          iconSize: 30,
                          onPressed: music.canSkipTracks
                              ? music.nextTrack
                              : null,
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                        IconButton(
                          tooltip: '播放列表',
                          iconSize: 30,
                          icon: const Icon(Icons.queue_music_rounded),
                          onPressed: () => showPlaybackQueue(
                            context,
                            music,
                            initialIndex: music.queueIndex,
                          ),
                        ),
                      ],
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
}
