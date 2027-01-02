part of 'mini_player.dart';

class _WidePlayerCard extends StatelessWidget {
  const _WidePlayerCard({
    required this.music,
    required this.song,
    required this.artwork,

    this.more,
  });
  final MusicController music;
  final Song song;
  final Widget artwork;
  final VoidCallback? more;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final mini = more == null;
    final player = music.player;
    final info = Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: silk.isDark ? 0.36 : 0.12),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: artwork,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.playbackTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  letterSpacing: -0.1,
                ),
              ),
              const SizedBox(height: 1),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      song.playbackArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: silk.label2,
                      ),
                    ),
                  ),
                  if (music.resolvingSong == null &&
                      music.currentSongQuality != null)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: silk.chipActiveBorder,
                                width: 0.85,
                              ),
                              color: silk.accentSoft,
                            ),
                            child: _SongQualitySelector(music: music),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        _FavoriteButton(music: music, mini: mini, song: song, iconSize: 18),
      ],
    );
    final play = _PlaybackButton(music, compact: true);
    final queue = IconButton(
      tooltip: '播放列表',
      icon: const Icon(SolarIconsOutline.playlistMinimalistic2),
      onPressed: () =>
          showPlaybackQueue(context, music, initialIndex: music.queueIndex),
    );
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              PlaybackModeMenu(music: music, iconOnly: true, iconSize: 17),
              IconButton(
                tooltip: '上一首',
                onPressed: music.canSkipTracks ? music.previousTrack : null,
                icon: const Icon(SolarIconsBold.skipPrevious),
              ),
              if (mini)
                PlaybackAnimationTarget(
                  key: const ValueKey('mini_playback_animation_target'),
                  music: music,
                  destination: SongFlightDestination.playback,
                  child: play,
                )
              else
                play,
              IconButton(
                tooltip: '下一首',
                onPressed: music.canSkipTracks ? music.nextTrack : null,
                icon: const Icon(SolarIconsBold.skipNext),
              ),
              IconButton(
                tooltip: '添加到歌单',
                onPressed: () => choosePlaylistForSong(context, music, song),
                icon: const Icon(SolarIconsOutline.addSquare),
              ),
            ],
          ),
        ),
        _PlaybackProgress(key: ObjectKey(song), music: music, compact: true),
      ],
    );
    return PlayerGlassCard(
      coverUrl: song.cover,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            iconSize: 18,
            minimumSize: const Size.square(36),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: LayoutBuilder(
            builder: (context, size) {
              final narrow = size.maxWidth < 660;
              final actions = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _DesktopLyricsButton(iconSize: 18),
                  IconButton(
                    tooltip: '下载',
                    onPressed: music.canDownloadSong(song)
                        ? () => showSongDownload(context, music, song)
                        : null,
                    icon: const Icon(SolarIconsOutline.downloadMinimalistic),
                  ),
                  if (mini)
                    PlaybackAnimationTarget(music: music, child: queue)
                  else
                    queue,
                  if (more != null)
                    IconButton(
                      tooltip: '更多',
                      onPressed: more,
                      icon: const Icon(SolarIconsOutline.menuDots),
                    ),
                  const SizedBox(height: 22, child: VerticalDivider(width: 10)),
                  _VolumeButton(player: player, vertical: true, iconSize: 18),
                  if (size.maxWidth >= 820)
                    SizedBox(
                      width: 60,
                      child: StreamBuilder<double>(
                        stream: player.volumeStream,
                        initialData: player.volume,
                        builder: (context, snapshot) => SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 4,
                            ),
                          ),
                          child: Slider(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            value: (snapshot.data ?? player.volume).clamp(
                              0.0,
                              1.0,
                            ),
                            onChanged: player.setVolume,
                          ),
                        ),
                      ),
                    ),
                ],
              );
              if (size.maxWidth < 390) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    info,
                    controls,
                    FittedBox(child: actions),
                  ],
                );
              }
              if (narrow) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: info),
                        actions,
                      ],
                    ),
                    controls,
                  ],
                );
              }
              return Row(
                spacing: 12,
                children: [
                  Expanded(child: info),
                  SizedBox(
                    width: (size.maxWidth * .35).clamp(220, 440),
                    child: controls,
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: actions,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
