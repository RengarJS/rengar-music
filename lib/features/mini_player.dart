import 'package:rengar_music/features/widgets/skeleton_pulse.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:rengar_music/core/mobile_pickers.dart';
import 'package:rengar_music/features/player_orientation_button.dart';

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/app_errors.dart';

import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter, PointerDeviceKind;
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/lyrics_size_preference.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/playlist_picker.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/lyrics_view.dart';
import 'package:rengar_music/features/record_artwork.dart';
import 'package:rengar_music/features/player_background.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_download.dart';
import 'package:rengar_music/features/queue_add_animation.dart';
import 'package:rengar_music/features/sheet_header.dart';

part 'wide_player_card.dart';
part 'player_sheet.dart';
part 'duo_player.dart';
part 'flow_player.dart';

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
    this.compact = false,
  });

  final MusicController music;
  final bool qualityVisible;
  final bool compact;
  AudioPlayer get player => music.player;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress> {
  double? dragPosition;
  int seekGeneration = 0;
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
            final bufferedMs = (bufferedSnapshot.data ?? Duration.zero)
                .inMilliseconds
                .toDouble()
                .clamp(0.0, durationMs);
            const accessibilityStepMs = 5000.0;
            final decreasedPositionMs = (positionMs - accessibilityStepMs)
                .clamp(0.0, durationMs);
            final increasedPositionMs = (positionMs + accessibilityStepMs)
                .clamp(0.0, durationMs);
            final colors = Theme.of(context).colorScheme;
            final mobile = !widget.compact;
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
                  data: SliderTheme.of(context).copyWith(
                    showValueIndicator: ShowValueIndicator.onDrag,
                    trackHeight: 3,
                    trackShape: const RoundedRectSliderTrackShape(),
                    thumbShape: const HandleThumbShape(),
                    thumbSize: const WidgetStatePropertyAll(Size.square(12)),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                    activeTrackColor: colors.primary,
                    secondaryActiveTrackColor: colors.primary.withValues(
                      alpha: .32,
                    ),
                    inactiveTrackColor: colors.onSurface.withValues(alpha: .12),
                  ),
                  child: Overlay.wrap(
                    alwaysSizeToContent: true,
                    clipBehavior: Clip.none,
                    child: Slider(
                      padding: mobile
                          ? const EdgeInsets.only(top: 20, bottom: 4)
                          : EdgeInsets.zero,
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
            final elapsed = Text(
              _formatPlaybackTime(Duration(milliseconds: positionMs.round())),
            );
            final total = Text(_formatPlaybackTime(duration));
            final quality = widget.music.currentSongQuality == null
                ? null
                : ClipRect(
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
                  );
            if (mobile) {
              return Column(
                children: [
                  slider,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [elapsed, ?quality, total],
                  ),
                ],
              );
            }
            return DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.labelSmall!.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: Row(
                spacing: 8,
                children: [
                  elapsed,
                  Expanded(child: SizedBox(height: 24, child: slider)),
                  total,
                ],
              ),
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
    final String? selected;
    if (isMobileDevice(context)) {
      selected = await showMobileWheelPicker<String>(
        context: context,
        title: '切换音质',
        initialValue: music.currentSongQuality ?? qualities.first,
        options: [
          for (final quality in qualities)
            MobilePickerOption<String>(
              value: quality,
              label: music.qualityName(song, quality),
            ),
        ],
      );
    } else {
      selected = await showBubbleMenu<String>(
        context: context,
        menuKey: const ValueKey('song_quality_menu'),
        initialValue: music.currentSongQuality,
        items: [
          for (final quality in qualities)
            PopupMenuItem(
              value: quality,
              child: Text(
                music.qualityName(song, quality),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      );
    }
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
    final color = Theme.of(context).colorScheme.actionForeground;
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
                  Icon(SolarIconsOutline.altArrowUp, size: 18, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<Widget> _playerButtons(MusicController music) => [
  _FavoriteButton(music: music),
  IconButton(
    tooltip: '上一首',
    onPressed: music.canSkipTracks ? music.previousTrack : null,
    icon: const Icon(SolarIconsBold.skipPrevious),
  ),
  _PlaybackButton(music),
  IconButton(
    tooltip: '下一首',
    onPressed: music.canSkipTracks ? music.nextTrack : null,
    icon: const Icon(SolarIconsBold.skipNext),
  ),
];

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({
    required this.music,
    this.mini = false,
    this.song,
    this.iconSize,
  });

  final MusicController music;
  final bool mini;
  final Song? song;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final song = this.song ?? music.current!;
    final favorite = music.isFavorite(song);
    final silk = context.silk;
    return IconButton(
      iconSize: iconSize,
      tooltip: mini
          ? (favorite ? '从我喜欢的音乐移除' : '添加到我喜欢的音乐')
          : (favorite ? '取消喜欢' : '喜欢'),
      icon: Icon(
        favorite ? SolarIconsBold.heart : SolarIconsOutline.heart,
        color: favorite ? silk.heart : null,
      ),
      onPressed: () async {
        try {
          if (!Portal.isLoggedIn) {
            final ok = await showPortalLoginDialog(context);
            if (!ok || !context.mounted) return;
          }
          if (music.isFavorite(song)) {
            await music.removeSongFromPlaylist(LocalPlaylist.favoritesId, song);
          } else {
            await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);
          }
        } on PortalAuthRequiredException {
          if (context.mounted) {
            await showPortalLoginDialog(context);
          }
        } on ApiException catch (e) {
          if (context.mounted) {
            AppErrors.report(e, fallback: e.message);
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
  const _VolumeButton({
    required this.player,
    this.vertical = false,
    this.iconSize,
  });
  final bool vertical;
  final double? iconSize;

  final AudioPlayer player;

  void _showVolumeControl(BuildContext context) {
    var volume = player.volume.clamp(0.0, 1.0);
    if (isMobileDevice(context)) {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(
          alpha: context.silk.isDark ? 0.54 : 0.32,
        ),
        useSafeArea: false,
        builder: (sheetContext) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            final silk = ctx.silk;
            final bottomInset = MediaQuery.viewPaddingOf(ctx).bottom;
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(26),
              ),
              child: AppGlass(
                radius: 0,
                panel: true,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 38,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: silk.label3,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Text(
                            '音量调节',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: silk.label,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${(volume * 100).round()}%',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: silk.accentText,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          IconButton(
                            tooltip: '静音',
                            onPressed: () async {
                              setSheetState(() => volume = 0);
                              try {
                                await player.setVolume(0);
                              } catch (_) {}
                            },
                            icon: Icon(
                              SolarIconsOutline.volumeCross,
                              size: 20,
                              color: silk.label2,
                            ),
                          ),
                          Expanded(
                            child: AppSlider(
                              key: const ValueKey('volume_slider'),
                              value: volume,
                              semanticFormatterCallback: (value) =>
                                  '音量 ${(value * 100).round()}%',
                              onChanged: (value) async {
                                setSheetState(() => volume = value);
                                try {
                                  await player.setVolume(value);
                                } catch (_) {
                                  if (ctx.mounted) {
                                    AppErrors.report(
                                      Exception('设置音量失败，请重试'),
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                          IconButton(
                            tooltip: '最大音量',
                            onPressed: () async {
                              setSheetState(() => volume = 1);
                              try {
                                await player.setVolume(1);
                              } catch (_) {}
                            },
                            icon: Icon(
                              SolarIconsOutline.volumeLoud,
                              size: 20,
                              color: silk.label2,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      return;
    }

    final box = context.findRenderObject()! as RenderBox;
    final buttonTopLeft = box.localToGlobal(Offset.zero);
    final buttonCenterX = buttonTopLeft.dx + box.size.width / 2;
    final buttonBottom = buttonTopLeft.dy + box.size.height;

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
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: context.silk.popoverShadows,
                  ),
                  child: Material(
                    key: const ValueKey('volume_popup'),
                    color: Colors.transparent,
                    elevation: 0,
                    surfaceTintColor: Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    child: AppGlass(
                      panel: true,
                      radius: 16,
                      child: StatefulBuilder(
                        builder: (context, setPopupState) => Flex(
                          direction: vertical ? Axis.vertical : Axis.horizontal,
                          children: [
                            Expanded(
                              child: RotatedBox(
                                quarterTurns: vertical ? 3 : 0,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6,
                                    ),
                                  ),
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
                                          AppErrors.report(
                                            Exception('设置音量失败，请重试'),
                                          );
                                        }
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              height: vertical ? 36 : null,
                              width: 52,
                              child: Text(
                                '${(volume * 100).round()}%',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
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
      iconSize: iconSize,
      icon: Icon(
        (snapshot.data ?? player.volume) <= 0
            ? SolarIconsOutline.volumeCross
            : SolarIconsOutline.volumeLoud,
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

class PlayerGlassCard extends StatelessWidget {
  const PlayerGlassCard({
    super.key,
    required this.coverUrl,
    required this.child,
    this.radius = 22,
  });

  final String? coverUrl;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final borderRadius = BorderRadius.circular(radius);
    return ValueListenableBuilder<GlassSettings>(
      valueListenable: GlassSettings.current,
      builder: (_, settings, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: silk.dockShadows,
        ),
        child: AppGlass(
          radius: radius,
          tint: silk.frostBg,
          showRim: true,
          child: ClipRRect(
            borderRadius: borderRadius,
            child: PlayerBackground(
              coverUrl: coverUrl,
              opacity: settings.enabled ? 0.16 : 0.08,
              adaptSystemUi: false,
              child: child!,
            ),
          ),
        ),
      ),
      child: child,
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
  const _PlaybackButton(
    this.music, {
    this.detail = false,
    this.compact = false,
  });
  final bool compact;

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
        final buffering =
            playing && state?.processingState == ProcessingState.buffering;
        // Keep the tooltip and button mounted while the visual changes.
        final tooltip = loading ? '加载中' : playing ? '暂停' : '播放';
        final visual = loading || buffering
            ? RepaintBoundary(
                child: Builder(
                  builder: (context) => SizedBox.square(
                    dimension: IconTheme.of(context).size,
                    child: Center(
                      child: SizedBox.square(
                        dimension: detail ? 26 : 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: (detail || compact) ? Colors.white : null,
                          semanticsLabel: buffering ? '缓冲中' : '加载中',
                        ),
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
                    playing ? SolarIconsBold.pause : SolarIconsBold.play,
                    key: ValueKey(playing),
                    color: (detail || compact) ? Colors.white : null,
                  ),
                ),
              );
        final icon = ExcludeSemantics(child: visual);
        final silk = context.silk;
        if (compact) {
          return DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: silk.primaryButtonGradient,
              boxShadow: [
                BoxShadow(
                  color: silk.accentGlow.withValues(alpha: 0.38),
                  blurRadius: 12,
                  spreadRadius: -2,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: IconButton.filled(
              key: const ValueKey('player_playback_button'),
              tooltip: tooltip,
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                disabledBackgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                padding: EdgeInsets.zero,
                fixedSize: const Size.square(36),
              ),
              onPressed: loading ? null : music.togglePlayback,
              icon: icon,
            ),
          );
        }
        if (detail) {
          return DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: silk.primaryButtonGradient,
              boxShadow: [
                BoxShadow(
                  color: silk.accentGlow.withValues(alpha: 0.44),
                  blurRadius: 18,
                  spreadRadius: -2,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: IconButton.filled(
              key: const ValueKey('player_playback_button'),
              tooltip: tooltip,
              iconSize: 26,
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                disabledBackgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(15),
              ),
              onPressed: loading ? null : music.togglePlayback,
              icon: icon,
            ),
          );
        }
        return IconButton(
          iconSize: 22,
          tooltip: tooltip,
          onPressed: loading ? null : music.togglePlayback,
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
          ? const Icon(SolarIconsOutline.musicNote2, size: 22)
          : Image(
              frameBuilder: artworkFrame,
              image: artworkImageProvider(song.cover!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Icon(SolarIconsOutline.musicNote2, size: 22),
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
                listenable: Listenable.merge([music, DuoMode.style]),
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
                                  SolarIconsOutline.altArrowDown,
                                  size: 24,
                                ),
                              ),
                            ),
                            const Expanded(
                              child: Center(
                                child: SingleChildScrollView(
                                  child: EmptyStateView(
                                    icon: SolarIconsOutline.musicNotes,
                                    title: '暂无播放中的歌曲',
                                    subtitle: '选择一首喜欢的音乐开始播放',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : DuoMode.style.value != PlayerStyle.classic
                    ? _PlayerSheet(
                        music: music,
                        cover: cover,
                        style: DuoMode.style.value,
                      )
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
        child: wideLayout
            ? _WidePlayerCard(
                music: music,
                song: song,
                artwork: cover(context, song, 40),
              )
            : PlayerGlassCard(
                coverUrl: song.cover,
                child: Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 9, 10, 11),
                      child: Row(
                        children: [
                          Expanded(
                            child: ClipRect(
                              child: AnimatedSwitcher(
                                duration: MediaQuery.disableAnimationsOf(
                                  context,
                                )
                                    ? Duration.zero
                                    : const Duration(milliseconds: 280),
                                switchInCurve: Curves.easeInOut,
                                switchOutCurve: Curves.easeInOut,
                                transitionBuilder: (child, animation) =>
                                    _slide(child, animation, Offset(_entry, 0)),
                                child: Row(
                                  key: ValueKey((
                                    song.source,
                                    song.sourceId,
                                    song.id,
                                  )),
                                  children: [
                                    if (resolvingSong != null)
                                      artwork
                                    else
                                      RotatingArtwork(
                                        player: music.player,
                                        child: artwork,
                                      ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            song.playbackTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                          Text(
                                            song.playbackArtist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: context.silk.label2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const _DesktopLyricsButton(iconSize: 22),
                          _FavoriteButton(
                            music: music,
                            mini: true,
                            song: resolvingSong,
                            iconSize: 22,
                          ),
                          PlaybackAnimationTarget(
                            key: const ValueKey(
                              'mini_playback_animation_target',
                            ),
                            music: music,
                            destination: SongFlightDestination.playback,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(child: _PlaybackButton(music)),
                            ),
                          ),
                          PlaybackAnimationTarget(
                            music: music,
                            child: IconButton(
                              tooltip: '播放列表',
                              iconSize: 22,
                              icon: const Icon(
                                SolarIconsOutline.playlistMinimalistic2,
                              ),
                              onPressed: () =>
                                  showPlaybackQueue(context, music),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 0,
                      child: _MiniProgressLine(music: music),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _DesktopLyricsButton extends StatelessWidget {
  const _DesktopLyricsButton({this.iconSize});

  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final lyrics = DesktopLyricsScope.maybeOf(context);
    if (lyrics == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: lyrics,
      builder: (context, _) => IconButton(
        tooltip: lyrics.visible ? '关闭桌面歌词' : '打开桌面歌词',
        iconSize: iconSize,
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
      size: Size.square(IconTheme.of(context).size ?? 24),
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
      9.0 * scale,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.85 * scale,
    );
    // Keep the font's natural line metrics so CJK fallback glyphs stay centered.
    final text = TextPainter(
      text: TextSpan(
        text: '词',
        style: TextStyle(
          color: color,
          fontSize: 11.5 * scale,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    text.paint(
      canvas,
      Offset(
        (size.width - text.width) / 2 + .25 * scale,
        (size.height - text.height) / 2,
      ),
    );
    text.dispose();
    if (!active) {
      final start = Offset(size.width * .17, size.height * .17);
      final end = Offset(size.width * .83, size.height * .83);
      canvas.drawLine(
        start,
        end,
        Paint()
          ..blendMode = BlendMode.clear
          ..strokeWidth = 3.8 * scale
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = color
          ..strokeWidth = 1.85 * scale
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DesktopLyricsIconPainter oldDelegate) =>
      active != oldDelegate.active || color != oldDelegate.color;
}

class _MiniProgressLine extends StatelessWidget {
  const _MiniProgressLine({required this.music});

  final MusicController music;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final player = music.player;
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      initialData: player.duration,
      builder: (context, durationSnap) {
        final durationMs = (durationSnap.data ?? Duration.zero).inMilliseconds;
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          initialData: player.position,
          builder: (context, positionSnap) {
            final ratio = durationMs <= 0
                ? 0.0
                : ((positionSnap.data ?? Duration.zero).inMilliseconds /
                          durationMs)
                      .clamp(0.0, 1.0);
            return SizedBox(
              height: 2.5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: silk.fill2),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: ratio,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: silk.accentGradient,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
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
            Icon(icon, size: 22),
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
