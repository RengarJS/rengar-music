import 'package:rengar_music/features/widgets/skeleton_pulse.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/mobile_pickers.dart';

import 'dart:io';

import 'package:rengar_music/core/file_location.dart';
import 'package:rengar_music/core/local_audio.dart' show importedFile;
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/sheet_header.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/features/queue_add_animation.dart';
import 'package:rengar_music/features/playlist_picker.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_download.dart';

String _modeLabel(PlaybackMode mode) => switch (mode) {
  PlaybackMode.sequential => '顺序播放',
  PlaybackMode.repeatAll => '列表循环',
  PlaybackMode.repeatOne => '单曲循环',
  PlaybackMode.shuffle => '随机播放',
  PlaybackMode.repeatCount => '设置次数',
};

IconData _modeIcon(PlaybackMode mode) => switch (mode) {
  PlaybackMode.sequential => SolarIconsOutline.repeat,
  PlaybackMode.repeatAll => SolarIconsOutline.repeat,
  PlaybackMode.repeatOne => SolarIconsOutline.repeatOne,
  PlaybackMode.shuffle => SolarIconsOutline.shuffle,
  PlaybackMode.repeatCount => SolarIconsOutline.repeatOne,
};

class PlaybackModeMenu extends StatelessWidget {
  const PlaybackModeMenu({
    super.key,
    required this.music,
    this.iconOnly = false,
    this.iconSize,
  });

  final MusicController music;
  final bool iconOnly;
  final double? iconSize;

  Future<void> _setCount(BuildContext context) async {
    var input = '${music.playbackCount}';
    final count = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        String? error;
        return StatefulBuilder(
          builder: (context, setState) => GlassAlertDialog(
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
              GlassButton.ghost(
                onPressed: () => Navigator.pop(dialogContext),
                label: const Text('取消'),
              ),
              GlassButton.primary(
                onPressed: () {
                  final value = int.tryParse(input.trim());
                  if (value == null || value < 2 || value > 999) {
                    setState(() => error = '请输入 2 到 999 之间的整数');
                    return;
                  }
                  Navigator.pop(dialogContext, value);
                },
                label: const Text('确定'),
              ),
            ],
          ),
        );
      },
    );
    if (count != null) music.setPlaybackCount(count);
  }

  Future<void> _showModeMenu(BuildContext context) async {
    const modes = [
      PlaybackMode.shuffle,
      PlaybackMode.sequential,
      PlaybackMode.repeatOne,
      PlaybackMode.repeatCount,
    ];
    final PlaybackMode? selected;
    if (isMobileDevice(context)) {
      selected = await showMobileWheelPicker<PlaybackMode>(
        context: context,
        title: '播放方式',
        initialValue: modes.contains(music.playbackMode)
            ? music.playbackMode
            : PlaybackMode.sequential,
        options: [
          for (final mode in modes)
            MobilePickerOption<PlaybackMode>(
              value: mode,
              label: _modeLabel(mode),
            ),
        ],
      );
    } else {
      selected = await showBubbleMenu<PlaybackMode>(
        context: context,
        menuKey: const ValueKey('playback_mode_menu'),
        initialValue: music.playbackMode,
        items: [
          for (final mode in modes)
            PopupMenuItem(value: mode, child: Text(_modeLabel(mode))),
        ],
      );
    }
    if (!context.mounted || selected == null) return;
    if (selected == PlaybackMode.repeatCount) {
      await _setCount(context);
    } else {
      music.setPlaybackMode(selected);
    }
  }

  @override
  Widget build(BuildContext context) => iconOnly
      ? Builder(
          builder: (buttonContext) => IconButton(
            tooltip: '播放方式',
            iconSize: iconSize,
            icon: Icon(_modeIcon(music.playbackMode)),
            onPressed: () => _showModeMenu(buttonContext),
          ),
        )
      : Tooltip(
          message: '播放模式',
          child: InkWell(
            onTap: () => _showModeMenu(context),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_modeIcon(music.playbackMode), size: 20),
                  const SizedBox(width: 8),
                  Text(
                    music.playbackMode == PlaybackMode.repeatCount
                        ? '播放 ${music.playbackCount} 次'
                        : _modeLabel(music.playbackMode),
                  ),
                ],
              ),
            ),
          ),
        );
}

Future<void> showPlaybackQueue(
  BuildContext context,
  MusicController music, {
  int? initialIndex,
}) {
  final device = ProviderScope.containerOf(context).read(deviceInfoProvider);
  if (device.isPc || device.isPad) {
    return showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) => Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: MediaQuery.sizeOf(context).width.clamp(0.0, 440.0).toDouble(),
          height: MediaQuery.sizeOf(context).height,
          child: Material(
            color: Colors.transparent,
            elevation: 0,
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: AppGlass(
              radius: 0,
              panel: true,
              child: SafeArea(
                left: false,
                right: false,
                child: ScaffoldMessenger(
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    body: _QueueSheet(music: music, initialIndex: initialIndex),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
            child: child,
          ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    useSafeArea: true,
    builder: (context) => SheetBody(
      child: ScaffoldMessenger(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: _QueueSheet(music: music, initialIndex: initialIndex),
        ),
      ),
    ),
  );
}

/// A song row adds to the existing queue and plays on a single tap.
class QueueSongTile extends StatelessWidget {
  const QueueSongTile({
    super.key,
    required this.music,
    required this.song,
    required this.child,
    this.localPlaylistId,
    this.playlist,
  });

  final MusicController music;
  final Song song;
  final PlaylistEntry? playlist;
  final Widget child;
  final String? localPlaylistId;

  Future<void> _play(int index) => music.playQueueIndex(index);

  Future<void> _runAction(BuildContext context, _SongAction action) async {
    try {
      switch (action) {
        case _SongAction.play:
          await _play(
            music.addToQueue(
              song,
              playlist: playlist,
              localPlaylistId: localPlaylistId,
            ),
          );
        case _SongAction.playNext:
          final index = music.addToQueue(
            song,
            next: true,
            playlist: playlist,
            localPlaylistId: localPlaylistId,
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              glassSnackBar(
                content: Text(
                  index == music.queueIndex ? '歌曲正在播放' : '已设为下一首播放',
                ),
              ),
            );
          }
        case _SongAction.addToQueue:
          final queued = music.queue.any((item) => sameSong(item, song));
          if (!queued) {
            music.addToQueue(
              song,
              playlist: playlist,
              localPlaylistId: localPlaylistId,
            );
          }
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              glassSnackBar(content: Text(queued ? '歌曲已在播放列表中' : '已添加到播放列表')),
            );
          }
        case _SongAction.favorite:
          if (!Portal.isLoggedIn) {
            final ok = await showPortalLoginDialog(context);
            if (!ok || !context.mounted) return;
          }
          final existed = music.isFavorite(song);
          await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              glassSnackBar(
                content: Text(existed ? '歌曲已在我喜欢的音乐中' : '已添加到我喜欢的音乐'),
              ),
            );
          }
        case _SongAction.reveal:
          final file = await importedFile(song.id);
          if (!await file.exists()) {
            AppErrors.report(Exception('本地歌曲不存在，请重新导入'));
            return;
          }
          await revealFileLocation(file);
        case _SongAction.remove:
          await music.removeSongFromPlaylist(localPlaylistId!, song);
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
        AppErrors.report(Exception('操作失败，请重试'));
      }
    }
  }

  List<SongItemAction> _actions(BuildContext context) {
    return [
      if (music.canPlaySong(song)) ...[
        SongItemAction(
          label: '播放',
          icon: SolarIconsBold.play,
          onSelected: () => _runAction(context, _SongAction.play),
        ),
        SongItemAction(
          label: '下一首播放',
          icon: SolarIconsOutline.skipNext,
          onSelected: () => _runAction(context, _SongAction.playNext),
        ),
      ],
      SongItemAction(
        label: '添加到播放列表',
        icon: SolarIconsOutline.playlistMinimalistic2,
        onSelected: () => _runAction(context, _SongAction.addToQueue),
      ),
      if (localPlaylistId != LocalPlaylist.favoritesId)
        SongItemAction(
          label: '添加到我喜欢',
          icon: SolarIconsOutline.heart,
          onSelected: () => _runAction(context, _SongAction.favorite),
        ),
      SongItemAction(
        label: '添加到歌单',
        icon: SolarIconsOutline.addSquare,
        onSelected: () => choosePlaylistForSong(context, music, song),
      ),
      SongItemAction(
        label: '下载',
        icon: SolarIconsOutline.downloadMinimalistic,
        onSelected: !music.canDownloadSong(song)
            ? null
            : () => showSongDownload(context, music, song),
      ),
      if (localPlaylistId == LocalPlaylist.localId &&
          song.isLocalAudio &&
          (Platform.isMacOS || Platform.isWindows))
        SongItemAction(
          label: '打开文件位置',
          icon: SolarIconsOutline.folderOpen,
          onSelected: () => _runAction(context, _SongAction.reveal),
        ),
      if (localPlaylistId != null)
        SongItemAction(
          label: '从歌单移除',
          icon: SolarIconsOutline.minusCircle,
          onSelected: () => _runAction(context, _SongAction.remove),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: silk.separator, width: 0.5),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: MusicSongItem(
          tapIdentity: (song.id, song.source, song.sourceId),
          actionsBuilder: _actions,
          onTap: () {
            if (song.sourceId != null && !music.canPlaySong(song)) {
              AppErrors.report(
                FormatException(
                  music.enabledSources.isEmpty ? '播放插件未配置' : '当前音源无法播放这首歌曲',
                ),
              );
              return;
            }
            animateSongToPlayer(
              context,
              music,
              song,
              destination: SongFlightDestination.playback,
            );
            final index = music.addToQueue(
              song,
              playlist: playlist,
              localPlaylistId: localPlaylistId,
            );
            _play(index);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            child: child,
          ),
        ),
      ),
    );
  }
}

enum _SongAction { play, playNext, addToQueue, favorite, reveal, remove }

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

  Future<void> _shuffleQueue() async {
    await widget.music.shuffleQueue();
    if (mounted && scroll.hasClients) {
      await scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _confirmClearQueue() async {
    var clearCurrent = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => GlassAlertDialog(
          title: const Text('清空播放列表？'),
          content: AppCheckRow(
            label: '同时清除当前播放的歌曲',
            value: clearCurrent,
            onChanged: (value) => setDialogState(() => clearCurrent = value),
          ),
          actions: [
            GlassButton.ghost(
              onPressed: () => Navigator.pop(dialogContext, false),
              label: const Text('取消'),
            ),
            GlassButton.destructive(
              onPressed: () => Navigator.pop(dialogContext, true),
              label: const Text('清空'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      if (clearCurrent) {
        await widget.music.clearQueue();
      } else {
        await widget.music.clearQueueExceptCurrent();
      }
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.music,
    builder: (context, _) {
      final music = widget.music;
      return Column(
        children: [
          SheetHeader(
            title: '播放列表 (${music.queue.length})',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassButton.ghost(
                  compact: true,
                  onPressed: music.queue.length < 2 ? null : _shuffleQueue,
                  icon: const Icon(SolarIconsOutline.shuffle, size: 17),
                  label: const Text('随机排序'),
                ),
                GlassButton.ghost(
                  compact: true,
                  onPressed: music.queue.isEmpty ? null : _confirmClearQueue,
                  label: const Text('清空'),
                ),
              ],
            ),
          ),
          if (music.queueLoadError != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: RetryRefreshButton.compact(
                onPressed: music.recoverQueueLoading,
                tooltip: '重新加载',
              ),
            ),
          if (music.queueLoading) const LinearProgressIndicator(),
          Expanded(
            child: music.queue.isEmpty
                ? const Center(
                    child: SingleChildScrollView(
                      child: EmptyStateView(
                        icon: SolarIconsOutline.playlistMinimalistic2,
                        title: '播放列表为空',
                        subtitle: '选择任意歌曲即可开始播放',
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scroll,
                    itemCount: music.queue.length,
                    itemBuilder: (context, index) {
                      final song = music.queue[index];
                      final pending = music.resolvingSong;
                      final loading =
                          pending != null && sameSong(pending, song);
                      final selected = pending == null
                          ? index == music.queueIndex
                          : loading;
                      int currentIndex() => music.queue.indexWhere(
                        (item) => sameSong(item, song),
                      );
                      void playSong() {
                        final songIndex = currentIndex();
                        if (songIndex >= 0) music.playQueueIndex(songIndex);
                      }

                      void removeSong() {
                        final songIndex = currentIndex();
                        if (songIndex >= 0) music.removeQueueIndex(songIndex);
                      }

                      return MusicSongItem(
                        tapIdentity: (song.id, song.source, song.sourceId),
                        onTap: playSong,
                        child: ListTile(
                          selected: selected,
                          leading: _QueueArtwork(
                            cover: song.cover,
                            selected: selected,
                            loading: loading,
                            music: music,
                          ),
                          minTileHeight: 72,
                          title: SongDetails(song: song, selected: selected),
                          trailing: IconButton(
                            tooltip: '从播放列表移除',
                            icon: const Icon(
                              SolarIconsOutline.closeCircle,
                              size: 20,
                            ),
                            onPressed: removeSong,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
}

class _QueueArtwork extends StatelessWidget {
  const _QueueArtwork({
    required this.cover,
    required this.selected,
    required this.loading,
    required this.music,
  });

  final String? cover;
  final bool selected;
  final bool loading;
  final MusicController music;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const fallback = Center(
      child: Icon(SolarIconsOutline.musicNote2, size: 22),
    );
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ColoredBox(
              color: scheme.primaryContainer,
              child: cover == null || cover!.isEmpty
                  ? fallback
                  : Image(
                      frameBuilder: artworkFrame,
                      image: artworkImageProvider(cover!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
          ),
          if (selected)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: loading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: '正在加载',
                        ),
                      )
                    : StreamBuilder<PlayerState>(
                        stream: music.player.playerStateStream,
                        initialData: PlayerState(
                          music.player.playing,
                          music.player.processingState,
                        ),
                        builder: (context, snapshot) => _PlayingIndicator(
                          playing:
                              snapshot.data?.playing == true &&
                              snapshot.data?.processingState ==
                                  ProcessingState.ready,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlayingIndicator extends StatefulWidget {
  const _PlayingIndicator({required this.playing, required this.color});

  final bool playing;
  final Color color;

  @override
  State<_PlayingIndicator> createState() => _PlayingIndicatorState();
}

class _PlayingIndicatorState extends State<_PlayingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAnimation();
  }

  @override
  void didUpdateWidget(covariant _PlayingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateAnimation();
  }

  void _updateAnimation() {
    if (widget.playing && !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.playing ? '正在播放' : '已暂停',
    child: SizedBox(
      key: const ValueKey('queue_playing_indicator'),
      width: 14,
      height: 14,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(3, (index) {
            final phase = (_controller.value + index / 3) % 1;
            final height = 4.0 + 8.0 * (1 - (2 * phase - 1).abs());
            return Container(
              width: 2,
              height: height,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(1),
              ),
            );
          }),
        ),
      ),
    ),
  );
}
