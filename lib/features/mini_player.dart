import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/app_errors.dart';

import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/lyrics_size_preference.dart';
import 'package:rengar_music/features/playlist_picker.dart';
import 'package:rengar_music/features/lyrics_view.dart';
import 'package:rengar_music/features/record_artwork.dart';
import 'package:rengar_music/features/player_background.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_download.dart';
import 'package:rengar_music/features/queue_add_animation.dart';
import 'package:rengar_music/features/sheet_header.dart';

part 'player_sheet.dart';
part 'duo_player.dart';

final playerSheetVisible = ValueNotifier<bool>(false);
final playerWindowControlsVisible = ValueNotifier<bool>(true);
final playerWindowPointerActivity = ValueNotifier<int>(0);
Route<dynamic>? _playerSheetRoute;
Object? _playerSheetSession;

String _formatPlaybackTime(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$remainder';
}

class _PlaybackProgress extends StatefulWidget {
  const _PlaybackProgress({
    super.key,
    required this.music,
    this.qualityVisible = true,
    this.mini = false,
    this.desktopControls,
  });

  final MusicController music;
  final bool qualityVisible;
  final bool mini;
  final Widget? desktopControls;
  AudioPlayer get player => music.player;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress> {
  double? dragPosition;
  int seekGeneration = 0;
  bool _hovered = false;
  bool _pressed = false;

  Future<void> _seek(double value) async {
    final generation = seekGeneration;
    try {
      await widget.player.seek(Duration(milliseconds: value.round()));
    } finally {
      if (mounted && generation == seekGeneration) {
        setState(() => dragPosition = null);
      }
    }
  }

  Widget _miniProgress(double position, double total) {
    final active = _hovered || _pressed;
    final fraction = total == 0 ? 0.0 : position / total;
    return MouseRegion(
      cursor: total > 0 ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          double at(Offset point) =>
              (point.dx / constraints.maxWidth).clamp(0.0, 1.0) * total;
          return Listener(
            onPointerDown: (_) => setState(() => _pressed = true),
            onPointerUp: (_) => setState(() => _pressed = false),
            onPointerCancel: (_) => setState(() => _pressed = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: total == 0
                  ? null
                  : (event) => _seek(at(event.localPosition)),
              onHorizontalDragStart: total == 0
                  ? null
                  : (event) {
                      seekGeneration++;
                      setState(() => dragPosition = at(event.localPosition));
                    },
              onHorizontalDragUpdate: total == 0
                  ? null
                  : (event) =>
                        setState(() => dragPosition = at(event.localPosition)),
              onHorizontalDragEnd: total == 0
                  ? null
                  : (_) => _seek(dragPosition!),
              onHorizontalDragCancel: () {
                setState(() => dragPosition = null);
              },
              child: Align(
                alignment: Alignment.center,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  height: active ? 9 : 4,
                  child: Opacity(
                    opacity: active ? 1 : .55,
                    child: LinearProgressIndicator(
                      key: const ValueKey('mini_progress'),
                      borderRadius: BorderRadius.circular(5),
                      value: fraction,
                      semanticsLabel: '播放进度',
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration?>(
    stream: widget.player.durationStream,
    initialData: widget.player.duration,
    builder: (context, durationSnapshot) {
      final duration =
          widget.music.playbackError == null &&
              widget.music.resolvingSong == null
          ? durationSnapshot.data ?? Duration.zero
          : Duration.zero;
      final durationMs = duration.inMilliseconds.clamp(0, 1 << 53).toDouble();
      return StreamBuilder<Duration>(
        stream: widget.player.positionStream,
        initialData: widget.player.position,
        builder: (context, positionSnapshot) => StreamBuilder<Duration>(
          stream: widget.player.bufferedPositionStream,
          initialData: widget.player.bufferedPosition,
          builder: (context, bufferedSnapshot) {
            final positionMs =
                (dragPosition ??
                        (positionSnapshot.data ?? Duration.zero).inMilliseconds
                            .toDouble())
                    .clamp(0.0, durationMs);
            if (widget.mini) {
              return _miniProgress(positionMs, durationMs);
            }
            final bufferedMs = (bufferedSnapshot.data ?? Duration.zero)
                .inMilliseconds
                .toDouble()
                .clamp(0.0, durationMs);
            const accessibilityStepMs = 5000.0;
            final decreasedPositionMs = (positionMs - accessibilityStepMs)
                .clamp(0.0, durationMs);
            final increasedPositionMs = (positionMs + accessibilityStepMs)
                .clamp(0.0, durationMs);
            final slider = Semantics(
              container: Platform.isWindows,
              slider: Platform.isWindows,
              label: Platform.isWindows ? '播放进度' : null,
              value: Platform.isWindows
                  ? _formatPlaybackTime(
                      Duration(milliseconds: positionMs.round()),
                    )
                  : null,
              decreasedValue: Platform.isWindows
                  ? _formatPlaybackTime(
                      Duration(milliseconds: decreasedPositionMs.round()),
                    )
                  : null,
              increasedValue: Platform.isWindows
                  ? _formatPlaybackTime(
                      Duration(milliseconds: increasedPositionMs.round()),
                    )
                  : null,
              onDecrease: Platform.isWindows && durationMs > 0 && positionMs > 0
                  ? () => unawaited(
                      widget.player.seek(
                        Duration(milliseconds: decreasedPositionMs.round()),
                      ),
                    )
                  : null,
              onIncrease:
                  Platform.isWindows &&
                      durationMs > 0 &&
                      positionMs < durationMs
                  ? () => unawaited(
                      widget.player.seek(
                        Duration(milliseconds: increasedPositionMs.round()),
                      ),
                    )
                  : null,
              child: ExcludeSemantics(
                excluding: !Platform.isWindows,
                child: SliderTheme(
                  data: SliderTheme.of(context)
                      .copyWith(showValueIndicator: ShowValueIndicator.onDrag),
                  child: Overlay.wrap(
                    alwaysSizeToContent: true,
                    clipBehavior: Clip.none,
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
                      onChangeEnd: durationMs > 0 ? _seek : null,
                    ),
                  ),
                ),
              ),
            );
            final labels = Stack(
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
                  ClipRect(
                    child: IgnorePointer(
                      ignoring: !widget.qualityVisible,
                      child: ExcludeSemantics(
                        excluding: !widget.qualityVisible,
                        child: AnimatedSlide(
                          offset: widget.qualityVisible
                              ? Offset.zero
                              : const Offset(0, 1),
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeInOutCubic,
                          child: AnimatedOpacity(
                            opacity: widget.qualityVisible ? 1 : 0,
                            duration: const Duration(milliseconds: 300),
                            child: _SongQualitySelector(music: widget.music),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
            if (widget.desktopControls == null) {
              return Column(children: [slider, labels]);
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                labels,
                SizedBox(height: 32, child: slider),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: widget.desktopControls,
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
                                                music.qualityName(
                                                  song,
                                                  quality,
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
                    music.qualityName(music.current!, quality),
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
            AppErrors.report(Exception('保存失败，请重试'));
          }
        }
      },
    );
  }
}

class _VolumeButton extends StatelessWidget {
  const _VolumeButton({required this.player, this.vertical = false});
  final bool vertical;

  final AudioPlayer player;

  void _showVolumeControl(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    final buttonTopLeft = box.localToGlobal(Offset.zero);
    final buttonCenterX = buttonTopLeft.dx + box.size.width / 2;
    final buttonBottom = buttonTopLeft.dy + box.size.height;
    var volume = player.volume.clamp(0.0, 1.0);

    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      barrierLabel: '关闭音量调节',
      useSafeArea: false,
      builder: (dialogContext) => LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - 16).clamp(
            0.0,
            vertical ? 64.0 : 224.0,
          );
          final height = (constraints.maxHeight - 16).clamp(
            0.0,
            vertical ? 208.0 : 60.0,
          );
          final left = (buttonCenterX - width / 2).clamp(
            8.0,
            constraints.maxWidth - width - 8,
          );
          final above = buttonTopLeft.dy - height - 8;
          final top = (above >= 8 ? above : buttonBottom + 8).clamp(
            8.0,
            constraints.maxHeight - height - 8,
          );
          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                width: width,
                height: vertical ? height : null,
                child: Material(
                  key: const ValueKey('volume_popup'),
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  elevation: 4,
                  surfaceTintColor: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  child: StatefulBuilder(
                    builder: (context, setPopupState) => Flex(
                      direction: vertical ? Axis.vertical : Axis.horizontal,
                      children: [
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: vertical ? 3 : 0,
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
                                    AppErrors.report(Exception('设置音量失败，请重试'));
                                  }
                                }
                              },
                            ),
                          ),
                        ),
                        SizedBox(
                          height: vertical ? 36 : null,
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
  const _MiniPlayerCard({
    required this.progress,
    required this.progressHeight,
    required this.coverUrl,
    required this.children,
  });

  final Widget progress;
  final double progressHeight;
  final String? coverUrl;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final card = ClipRRect(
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
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(top: progressHeight / 2),
          child: card,
        ),
        Positioned(
          top: 0,
          left: 18,
          right: 18,
          height: progressHeight,
          child: progress,
        ),
      ],
    );
  }
}

class MusicMiniPlayer extends StatefulWidget {
  const MusicMiniPlayer({
    super.key,
    required this.music,
    this.wideLayout = false,
  });

  final MusicController music;
  final bool wideLayout;

  @override
  State<MusicMiniPlayer> createState() => _MusicMiniPlayerState();
}

Widget _slide(Widget child, Animation<double> animation, Offset entry) =>
    AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final outgoing = animation.status == AnimationStatus.reverse;
        return FractionalTranslation(
          translation: entry * ((1 - animation.value) * (outgoing ? -1 : 1)),
          child: child,
        );
      },
    );

class _PlaybackButton extends StatelessWidget {
  const _PlaybackButton(this.music, {this.detail = false});

  final MusicController music;
  final bool detail;

  @override
  Widget build(BuildContext context) {
    final player = music.player;
    return StreamBuilder<PlayerState>(
      key: ObjectKey(player),
      stream: player.playerStateStream,
      initialData: PlayerState(player.playing, player.processingState),
      builder: (context, snapshot) {
        final state = snapshot.data;
        final loading =
            music.resolvingSong != null ||
            (music.playbackError == null &&
                state?.processingState == ProcessingState.loading);
        final playing =
            music.playbackError == null &&
            state?.playing == true &&
            state?.processingState != ProcessingState.completed;
        final colors = Theme.of(context).colorScheme;
        final icon = loading
            ? RepaintBoundary(
                child: SizedBox.square(
                  dimension: detail ? 38 : 22,
                  child: Center(
                    child: SizedBox.square(
                      dimension: detail ? 26 : 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: detail ? colors.onSurfaceVariant : null,
                        semanticsLabel: 'Loading',
                      ),
                    ),
                  ),
                ),
              )
            : ClipRect(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  transitionBuilder: (child, animation) =>
                      _slide(child, animation, const Offset(0, 1)),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    key: ValueKey(playing),
                    color: detail ? colors.onPrimary : null,
                  ),
                ),
              );
        if (detail) {
          return IconButton.filled(
            key: const ValueKey('player_playback_button'),
            iconSize: 38,
            onPressed: loading ? null : music.togglePlayback,
            icon: icon,
          );
        }
        if (loading) return icon;
        return IconButton(
          tooltip: playing ? '暂停' : '播放',
          onPressed: music.togglePlayback,
          icon: icon,
        );
      },
    );
  }
}

class _MusicMiniPlayerState extends State<MusicMiniPlayer> {
  bool get _isDesktop =>
      widget.wideLayout &&
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(deviceInfoProvider).isPc;

  double _distance = 0;
  double _entry = 1;

  void _skip(bool next) {
    if (!widget.music.canSkipTracks) return;
    _entry = next ? 1 : -1;
    if (next) {
      widget.music.nextTrack();
    } else {
      widget.music.previousTrack();
    }
  }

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
    final music = widget.music;
    final wideLayout = widget.wideLayout;
    final previousRoute = _playerSheetRoute;
    if (playerSheetVisible.value && previousRoute == null) return;
    final session = Object();
    _playerSheetSession = session;
    if (previousRoute != null && previousRoute.isActive) {
      previousRoute.navigator?.removeRoute(previousRoute);
    }
    _playerSheetRoute = null;
    final viewPadding = MediaQueryData.fromView(View.of(context)).padding;
    playerSheetVisible.value = true;
    try {
      Widget buildPlayer(BuildContext sheetContext) {
        _playerSheetRoute = ModalRoute.of(sheetContext);
        return Material(
          key: const ValueKey('player_page'),
          color: Theme.of(sheetContext).colorScheme.surface,
          child: MediaQuery(
            data: MediaQuery.of(sheetContext).copyWith(
              padding: viewPadding.copyWith(
                top: Platform.isMacOS
                    ? 28
                    : Platform.isWindows
                    ? 32
                    : viewPadding.top,
              ),
            ),
            child: SizedBox(
              width: double.infinity,
              height: MediaQuery.sizeOf(sheetContext).height,
              child: ListenableBuilder(
                listenable: Listenable.merge([music, DuoMode.enabled]),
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
                    : DuoMode.enabled.value
                    ? _PlayerSheet(music: music, cover: cover, duo: true)
                    : PlayerBackground(
                        coverUrl: music.current!.cover,
                        child: _PlayerSheet(
                          music: music,
                          cover: cover,
                          wideLayout: wideLayout,
                        ),
                      ),
              ),
            ),
          ),
        );
      }

      if (_isDesktop) {
        await Navigator.of(context).push<void>(
          PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => buildPlayer(context),
            transitionsBuilder: (_, animation, _, child) => SlideTransition(
              position: animation.drive(
                Tween<Offset>(
                  begin: const Offset(0, 1),
                  end: Offset.zero,
                ).chain(CurveTween(curve: Curves.easeOutCubic)),
              ),
              child: child,
            ),
          ),
        );
      } else {
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          enableDrag: false,
          useSafeArea: false,
          constraints: const BoxConstraints(maxWidth: double.infinity),
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: const RoundedRectangleBorder(),
          builder: buildPlayer,
        );
      }
    } finally {
      if (identical(_playerSheetSession, session)) {
        _playerSheetRoute = null;
        _playerSheetSession = null;
        playerSheetVisible.value = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final wideLayout = widget.wideLayout;
    final resolvingSong = music.resolvingSong;
    final song = resolvingSong ?? music.current;
    if (song == null) return const SizedBox.shrink();
    final artwork = ClipOval(child: cover(context, song, 46));
    return GestureDetector(
      onHorizontalDragStart: (_) => _distance = 0,
      onHorizontalDragUpdate: (details) =>
          _distance += details.primaryDelta ?? 0,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (_distance.abs() < 50 && velocity.abs() < 300) return;
        final direction = _distance.abs() >= 50 ? _distance : velocity;
        _skip(direction < 0);
      },
      child: InkWell(
        onTap: () => _openPlayer(context),
        hoverColor: Colors.transparent,
        child: _MiniPlayerCard(
          progressHeight: _isDesktop ? 10 : 24,
          progress: _PlaybackProgress(
            key: ValueKey((music.player, song.source, song.sourceId, song.id)),
            music: music,
            mini: true,
          ),
          coverUrl: song.cover,
          children: [
            Expanded(
              child: ClipRect(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  transitionBuilder: (child, animation) =>
                      _slide(child, animation, Offset(_entry, 0)),
                  child: Row(
                    key: ValueKey((song.source, song.sourceId, song.id)),
                    children: [
                      if (resolvingSong != null)
                        artwork
                      else
                        RotatingArtwork(player: music.player, child: artwork),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const _DesktopLyricsButton(),
            _FavoriteButton(music: music, mini: true, song: resolvingSong),
            if (wideLayout)
              IconButton(
                tooltip: '上一首',
                onPressed: music.canSkipTracks ? () => _skip(false) : null,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
            PlaybackAnimationTarget(
              key: const ValueKey('mini_playback_animation_target'),
              music: music,
              destination: SongFlightDestination.playback,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(child: _PlaybackButton(music)),
              ),
            ),
            if (wideLayout)
              IconButton(
                tooltip: '下一首',
                onPressed: music.canSkipTracks ? () => _skip(true) : null,
                icon: const Icon(Icons.skip_next_rounded),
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
