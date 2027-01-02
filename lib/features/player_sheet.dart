part of 'mini_player.dart';

enum _PlayerAction { playerStyle, fetchLyrics, sleepTimer }

class _PlayerSheet extends ConsumerStatefulWidget {
  const _PlayerSheet({
    required this.music,
    required this.cover,
    this.wideLayout = false,
    this.style = PlayerStyle.classic,
  });

  final MusicController music;
  final bool wideLayout;
  final PlayerStyle style;
  final Widget Function(BuildContext, Song, double) cover;

  @override
  ConsumerState<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends ConsumerState<_PlayerSheet> {
  final scrollController = ScrollController();
  Offset? dragStart;
  bool startedAtTop = false;
  int? lyricsPointer;
  final mobilePages = PageController();
  bool mobileLyricsVisible = false;
  final lyricsSize = ValueNotifier<int>(LyricsSizePreference.defaultSize);
  int lyricsSizeRevision = 0;
  bool showCoverArtwork = false;
  late final bool isDesktop;
  late final bool isMacOS;
  bool controlsVisible = true;
  bool pointerDown = false;
  late bool playing;
  Timer? controlsTimer;
  StreamSubscription<PlayerState>? playerStateSubscription;
  AudioPlayer? boundPlayer;

  @override
  void initState() {
    super.initState();
    lyricsSize.addListener(_onLyricsSizeChanged);
    LyricsSizePreference.changes.addListener(_loadLyricsSize);
    _loadLyricsSize();
    final device = ref.read(deviceInfoProvider);
    isDesktop = device.isPc;
    isMacOS = device.operatingSystem == 'macos';
    if (device.operatingSystem == 'windows') {
      playerWindowPointerActivity.addListener(_resetControlsTimer);
    }
    DuoMode.buttons.addListener(_resetControlsTimer);
    music.addListener(_bindPlayer);
    _bindPlayer();
  }

  void _onLyricsSizeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadLyricsSize() async {
    final revision = ++lyricsSizeRevision;
    final size = await LyricsSizePreference.load();
    if (mounted && revision == lyricsSizeRevision) lyricsSize.value = size;
  }

  Future<void> _changeLyricsSize(int size) async {
    ++lyricsSizeRevision;
    lyricsSize.value = size;
    try {
      await LyricsSizePreference.save(size);
    } catch (_) {
      if (mounted) {
        AppErrors.report(Exception('保存歌词大小失败，请重试'));
        await _loadLyricsSize();
      }
    }
  }

  void _bindPlayer() {
    if (identical(boundPlayer, music.player)) return;
    playerStateSubscription?.cancel();
    boundPlayer = music.player;
    playing =
        music.player.playing &&
        music.player.processingState == ProcessingState.ready;
    playerStateSubscription = music.player.playerStateStream.listen((state) {
      final isPlaying =
          state.playing && state.processingState == ProcessingState.ready;
      if (playing == isPlaying) return;
      playing = isPlaying;
      _resetControlsTimer();
    });
    _resetControlsTimer();
  }

  void _setWindowButtonsVisible(bool visible) {
    if (!isDesktop) return;
    playerWindowControlsVisible.value = visible;
    if (!isMacOS) return;
    unawaited(
      const MethodChannel('rengar_music/player_window_controls')
          .invokeMethod<void>('setVisible', visible)
          .catchError((_) {}),
    );
  }

  void _resetControlsTimer() {
    controlsTimer?.cancel();
    if (!controlsVisible && mounted) {
      setState(() => controlsVisible = true);
      _setWindowButtonsVisible(true);
    }
    final buttons = DuoMode.buttons.value;
    if (!buttons.enabled || pointerDown || !playing) return;
    if (widget.style == PlayerStyle.classic &&
        !widget.wideLayout &&
        !mobileLyricsVisible) {
      return;
    }
    controlsTimer = Timer(Duration(seconds: buttons.seconds), () {
      if (mounted && playing) {
        setState(() => controlsVisible = false);
        _setWindowButtonsVisible(false);
      }
    });
  }

  MusicController get music => widget.music;

  Future<void> showMoreActions() async {
    PlayerStyle? selectedStyle;
    final action = await showModalBottomSheet<_PlayerAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      useSafeArea: true,
      builder: (sheetContext) => SheetBody(
        child: Column(
          children: [
            const SheetHeader(title: '更多'),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    ValueListenableBuilder<PlayerStyle>(
                      valueListenable: DuoMode.style,
                      builder: (context, style, _) => _PlayerMoreRow(
                        icon: SolarIconsOutline.settings,
                        title: '播放页样式',
                        trailing: BubbleDropdown<PlayerStyle>(
                          pickerTitle: '播放页样式',
                          value: style,
                          items: [
                            for (final option in PlayerStyle.values)
                              DropdownMenuItem(
                                value: option,
                                child: Text(option.label),
                              ),
                          ],
                          onChanged: (value) {
                            if (value == style) return;
                            selectedStyle = value;
                            Navigator.pop(
                              sheetContext,
                              _PlayerAction.playerStyle,
                            );
                          },
                        ),
                      ),
                    ),
                    _PlayerMoreRow(
                      icon: SolarIconsOutline.playbackSpeed,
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
                          return BubbleDropdown<double>(
                            pickerTitle: '倍速播放',
                            value: current,
                            items: [
                              for (final speed in speeds)
                                DropdownMenuItem(
                                  value: speed,
                                  child: Text('${speed}x'),
                                ),
                            ],
                            onChanged: (speed) async {
                              try {
                                await music.player.setSpeed(speed);
                              } catch (_) {
                                if (sheetContext.mounted) {
                                  AppErrors.report(Exception('设置倍速失败，请重试'));
                                }
                              }
                            },
                          );
                        },
                      ),
                    ),
                    ListenableBuilder(
                      listenable: music,
                      builder: (context, _) => _PlayerMoreRow(
                        icon: SolarIconsOutline.subtitles,
                        title: '歌词时间调整',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '歌词慢 0.1 秒',
                              iconSize: 22,
                              onPressed: () => music.adjustLyricsOffset(-1),
                              icon: const Icon(SolarIconsOutline.minusCircle),
                            ),
                            Text(
                              '${(music.lyricsOffsetTenths / 10).toStringAsFixed(1)} 秒',
                            ),
                            IconButton(
                              tooltip: '歌词快 0.1 秒',
                              iconSize: 22,
                              onPressed: () => music.adjustLyricsOffset(1),
                              icon: const Icon(SolarIconsOutline.addCircle),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: lyricsSize,
                      builder: (context, size, _) => _PlayerMoreRow(
                        icon: SolarIconsOutline.text,
                        title: '歌词大小',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '缩小歌词',
                              iconSize: 22,
                              onPressed: size > LyricsSizePreference.minSize
                                  ? () => _changeLyricsSize(size - 2)
                                  : null,
                              icon: const Icon(SolarIconsOutline.minusCircle),
                            ),
                            Text('$size'),
                            IconButton(
                              tooltip: '放大歌词',
                              iconSize: 22,
                              onPressed: size < LyricsSizePreference.maxSize
                                  ? () => _changeLyricsSize(size + 2)
                                  : null,
                              icon: const Icon(SolarIconsOutline.addCircle),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _PlayerMoreRow(
                      icon: SolarIconsOutline.refresh,
                      title: '拉取歌词',
                      trailing: const SizedBox.shrink(),
                      onTap: () => Navigator.pop(
                        sheetContext,
                        _PlayerAction.fetchLyrics,
                      ),
                    ),
                    _PlayerMoreRow(
                      icon: SolarIconsOutline.stopwatchPause,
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
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _PlayerAction.playerStyle:
        try {
          await DuoMode.save(selectedStyle!);
        } catch (_) {
          if (mounted) AppErrors.report(Exception('保存播放页样式失败，请重试'));
        }
      case _PlayerAction.fetchLyrics:
        await music.loadLyrics(forceRefresh: true);
      case _PlayerAction.sleepTimer:
        await showSleepTimer();
      case null:
        break;
    }
  }

  Future<void> showSleepTimer() async {
    final int? selection;
    if (isMobileDevice(context)) {
      final options = <MobilePickerOption<int>>[
        if (music.sleepTimerEnd != null)
          const MobilePickerOption<int>(value: -1, label: '取消定时'),
        for (final minutes in [10, 20, 30, 60, 90, 120])
          MobilePickerOption<int>(value: minutes, label: '$minutes 分钟'),
        const MobilePickerOption<int>(value: 0, label: '自定义'),
      ];
      selection = await showMobileWheelPicker<int>(
        context: context,
        title: '定时暂停',
        initialValue: music.sleepTimerEnd != null ? -1 : 30,
        options: options,
      );
    } else {
      selection = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        useSafeArea: true,
        builder: (sheetContext) => SheetBody(
          child: Column(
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
                            const SizedBox(width: 4),
                            GlassButton.ghost(
                              compact: true,
                              onPressed: () => Navigator.pop(sheetContext, -1),
                              label: const Text('取消定时'),
                            ),
                          ],
                        ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final minutes in [10, 20, 30, 60, 90, 120])
                          AppGlassChip(
                            label: '$minutes 分钟',
                            onTap: () => Navigator.pop(sheetContext, minutes),
                          ),
                        AppGlassChip(
                          label: '自定义',
                          onTap: () => Navigator.pop(sheetContext, 0),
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
        builder: (context, setState) => GlassAlertDialog(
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
            GlassButton.ghost(
              onPressed: () => Navigator.pop(dialogContext),
              label: const Text('取消'),
            ),
            GlassButton.primary(
              onPressed: () {
                final minutes = int.tryParse(input.trim());
                if (minutes == null || minutes < 1 || minutes > 1440) {
                  setState(() => error = '请输入 1 到 1440 之间的整数');
                  return;
                }
                Navigator.pop(dialogContext, minutes);
              },
              label: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    LyricsSizePreference.changes.removeListener(_loadLyricsSize);
    lyricsSize.removeListener(_onLyricsSizeChanged);
    lyricsSize.dispose();
    controlsTimer?.cancel();
    DuoMode.buttons.removeListener(_resetControlsTimer);
    music.removeListener(_bindPlayer);
    playerStateSubscription?.cancel();
    playerWindowPointerActivity.removeListener(_resetControlsTimer);
    if (!controlsVisible) _setWindowButtonsVisible(true);
    mobilePages.dispose();
    scrollController.dispose();
    super.dispose();
  }

  Widget _progress() => _PlaybackProgress(
    key: ObjectKey(music.current),
    music: music,
    qualityVisible: controlsVisible,
  );

  static const _actionIconSize = 22.0;

  List<Widget> _actions() => [
    if (!widget.wideLayout) _playbackMode(),
    IconButton(
      tooltip: '下载',
      iconSize: _actionIconSize,
      onPressed: music.current != null && music.canDownloadSong(music.current!)
          ? () => showSongDownload(context, music, music.current!)
          : null,
      icon: const Icon(SolarIconsOutline.downloadMinimalistic),
    ),
    if (!widget.wideLayout)
      _VolumeButton(
        player: music.player,
        vertical: !widget.wideLayout,
        iconSize: _actionIconSize,
      ),
    IconButton(
      tooltip: '添加到歌单',
      iconSize: _actionIconSize,
      onPressed: () => choosePlaylistForSong(context, music, music.current!),
      icon: const Icon(SolarIconsOutline.addSquare),
    ),
    if (DesktopLyricsScope.maybeOf(context) != null)
      const _DesktopLyricsButton(iconSize: _actionIconSize),
    IconButton(
      tooltip: '更多',
      iconSize: _actionIconSize,
      icon: RotatedBox(
        quarterTurns: widget.wideLayout ? 1 : 0,
        child: const Icon(SolarIconsOutline.menuDots),
      ),
      onPressed: showMoreActions,
    ),
  ];

  Widget _playbackMode() =>
      PlaybackModeMenu(music: music, iconOnly: true, iconSize: _actionIconSize);

  List<Widget> _transport() => [
    _FavoriteButton(music: music, iconSize: _actionIconSize),
    ..._trackButtons(),
    _queueButton(),
  ];

  List<Widget> _trackButtons() => [
    IconButton(
      tooltip: '上一首',
      iconSize: widget.wideLayout ? 24 : 22,
      padding: widget.wideLayout ? const EdgeInsets.all(8) : null,
      onPressed: music.canSkipTracks ? music.previousTrack : null,
      icon: const Icon(SolarIconsBold.skipPrevious),
    ),
    _PlaybackButton(music, detail: true),
    IconButton(
      tooltip: '下一首',
      iconSize: widget.wideLayout ? 24 : 22,
      padding: widget.wideLayout ? const EdgeInsets.all(8) : null,
      onPressed: music.canSkipTracks ? music.nextTrack : null,
      icon: const Icon(SolarIconsBold.skipNext),
    ),
  ];

  Widget _queueButton() => IconButton(
    tooltip: '播放列表',
    iconSize: _actionIconSize,
    icon: const Icon(SolarIconsOutline.playlistMinimalistic2),
    onPressed: () =>
        showPlaybackQueue(context, music, initialIndex: music.queueIndex),
  );

  Widget _wideBar(double bottomPadding) => _animatedControls(
    visible: controlsVisible,
    direction: 1,
    collapse: true,
    child: Padding(
      padding: EdgeInsets.fromLTRB(18, 16, 18, 16 + bottomPadding),
      child: _WidePlayerCard(
        music: music,
        song: music.current!,
        artwork: widget.cover(context, music.current!, 40),
        more: showMoreActions,
      ),
    ),
  );

  Widget _artworkStage(double coverSize) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    child: showCoverArtwork
        ? Center(
            key: const ValueKey('sculptural_cover'),
            child: Container(
              width: coverSize * 0.86,
              height: coverSize * 0.86,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: context.silk.isDark ? 0.56 : 0.22,
                    ),
                    blurRadius: 34,
                    spreadRadius: -4,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: widget.cover(context, music.current!, coverSize * 0.86),
              ),
            ),
          )
        : RecordArtwork(
            key: const ValueKey('record_artwork'),
            player: music.player,
            sourceId: music.current!.source,
            artwork: widget.cover(context, music.current!, coverSize),
          ),
  );

  Widget _coverModeToggle() => AppSegmentedControl<bool>(
    key: const ValueKey('player_cover_mode_toggle'),
    height: 34,
    frosted: true,
    selected: showCoverArtwork,
    onChanged: (value) => setState(() => showCoverArtwork = value),
    options: const [
      (value: false, label: '黑胶'),
      (value: true, label: '封面'),
    ],
  );

  Widget _wideHeader(double topPadding) {
    final header = Padding(
      padding: EdgeInsets.fromLTRB(30, topPadding + 8, 30, 0),
      child: Row(
        children: [
          InsetGlassIconButton(
            tooltip: '关闭播放页',
            frosted: true,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(SolarIconsOutline.altArrowDown, size: 24),
          ),
          const Spacer(),
          _coverModeToggle(),
          const Spacer(),
          const SizedBox(width: 48),
        ],
      ),
    );
    return _animatedControls(
      visible: controlsVisible,
      direction: -1,
      collapse: true,
      child: header,
    );
  }

  Widget buildWideContent(BoxConstraints constraints, double bottomInset) {
    final contentWidth = (constraints.maxWidth - 60).clamp(0.0, 1120.0);
    final textScaler = MediaQuery.textScalerOf(context);
    double lineHeight(TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: '歌曲', style: style),
        textDirection: Directionality.of(context),
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final titleStyle = Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontWeight: FontWeight.w800);
    final detailsHeight =
        16 +
        lineHeight(titleStyle) +
        4 +
        lineHeight(DefaultTextStyle.of(context).style);
    final gap = (contentWidth * .08).clamp(0.0, 64.0);
    final leftWidth = ((contentWidth - gap) * .46).clamp(0.0, 440.0);
    final lyricsWidth = contentWidth - gap - leftWidth;
    Widget content(BoxConstraints constraints) {
      final coverSize = (constraints.maxHeight - 2 * detailsHeight).clamp(
        leftWidth.clamp(0.0, 100.0),
        leftWidth,
      );
      Widget songDetails() => Column(
        children: [
          const SizedBox(height: 16),
          Text(
            music.current!.playbackTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
          const SizedBox(height: 4),
          Text(
            music.current!.playbackArtist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );
      return SingleChildScrollView(
        controller: scrollController,
        key: const ValueKey('wide_player_content'),
        child: Column(
          children: [
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: songDetails(),
            ),
            SizedBox(
              key: const ValueKey('player_cover'),
              width: coverSize,
              height: coverSize,
              child: _artworkStage(coverSize),
            ),
            songDetails(),
          ],
        ),
      );
    }

    final margin = (constraints.maxWidth - contentWidth) / 2;
    return Stack(
      children: [
        Positioned(
          right: margin,
          top: 0,
          bottom: 0,
          width: lyricsWidth,
          child: _fullLyrics(),
        ),
        Column(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(left: margin),
                  child: SizedBox(
                    width: leftWidth,
                    child: LayoutBuilder(builder: (_, size) => content(size)),
                  ),
                ),
              ),
            ),
            _wideBar(isDesktop ? bottomInset : 0),
          ],
        ),
      ],
    );
  }

  Widget _lyrics({bool preview = false}) {
    if (music.lyricsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (music.lyrics.isEmpty) {
      final error = music.lyricsError;
      if (error != null && error != '暂无歌词' && error != '未配置歌词来源') {
        return Center(
          child: preview
              ? RetryRefreshButton.compact(
                  tooltip: '重新获取歌词',
                  onPressed: () => music.loadLyrics(forceRefresh: true),
                )
              : RetryRefreshButton(
                  tooltip: '重新获取歌词',
                  onPressed: () => music.loadLyrics(forceRefresh: true),
                ),
        );
      }
      final label = error ?? '暂无歌词';
      if (preview) {
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        return Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(SolarIconsOutline.subtitles, size: 18, color: muted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted),
                ),
              ),
            ],
          ),
        );
      }
      return Center(
        child: SingleChildScrollView(
          child: EmptyStateView(
            icon: SolarIconsOutline.subtitles,
            title: label,
            subtitle: error == '未配置歌词来源' ? '启用支持歌词的插件后即可查看' : null,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          ),
        ),
      );
    }
    final size = lyricsSize.value.toDouble();
    if (preview) {
      return LyricsPreview(
        player: music.player,
        lines: music.lyrics,
        offset: music.lyricsOffset,
        fontSize: size,
      );
    }
    return LyricsView(
      floatingControls: true,
      key: ObjectKey(music.lyrics),
      player: music.player,
      lines: music.lyrics,
      offset: music.lyricsOffset,
      fontSize: size,
    );
  }

  Widget _fullLyrics() => Listener(
    key: const ValueKey('player_lyrics_area'),
    onPointerDown: (event) => lyricsPointer = event.pointer,
    child: _lyrics(),
  );

  Widget _mobileSongInfo() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: double.infinity,
        child: Text(
          music.current!.playbackTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge!
              .copyWith(fontSize: 25, fontWeight: FontWeight.w800),
        ),
      ),
      Text(
        music.current!.playbackArtist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );

  Widget _mobilePlayer() => Column(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxCoverSize = (constraints.maxWidth - 60).clamp(
              100.0,
              330.0,
            );
            final coverSize = (constraints.maxHeight - 260).clamp(
              100.0,
              maxCoverSize,
            );
            final lyricsHeight =
                82.0 * lyricsSize.value / LyricsSizePreference.defaultSize;
            return SingleChildScrollView(
              controller: scrollController,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(30, 20, 30, 0),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 20).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _animatedControls(
                        visible: controlsVisible,
                        direction: -1,
                        child: Row(
                          children: [
                            InsetGlassIconButton(
                              tooltip: '关闭播放页',
                              frosted: true,
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(
                                SolarIconsOutline.altArrowDown,
                                size: 24,
                              ),
                            ),
                            const Spacer(),
                            _coverModeToggle(),
                            const Spacer(),
                            const SizedBox(width: 48),
                          ],
                        ),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(minHeight: coverSize + 120),
                        child: Column(
                          children: [
                            const SizedBox(height: 16),
                            SizedBox.square(
                              key: const ValueKey('player_cover'),
                              dimension: coverSize,
                              child: _artworkStage(coverSize),
                            ),
                            const SizedBox(height: 25),
                            _mobileSongInfo(),
                          ],
                        ),
                      ),
                      Listener(
                        onPointerDown: (event) => lyricsPointer = event.pointer,
                        child: SizedBox(
                          key: const ValueKey('player_lyrics_area'),
                          height: lyricsHeight,
                          width: double.infinity,
                          child: Semantics(
                            button: true,
                            label: '查看完整歌词',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => mobilePages.animateToPage(
                                1,
                                duration: const Duration(milliseconds: 320),
                                curve: Curves.easeInOutCubic,
                              ),
                              child: _lyrics(preview: true),
                            ),
                          ),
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
                _progress(),
                _animatedControls(
                  visible: controlsVisible,
                  direction: 1,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [..._actions()],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [..._transport()],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (_) => _resetControlsTimer(),
    cursor: controlsVisible ? MouseCursor.defer : SystemMouseCursors.none,
    child: Listener(
      onPointerDown: (event) {
        pointerDown = true;
        final waking = !controlsVisible;
        _resetControlsTimer();
        if (widget.style != PlayerStyle.classic || waking) return;
        dragStart = event.position;
        startedAtTop =
            event.pointer != lyricsPointer &&
            (!scrollController.hasClients || scrollController.offset <= 0);
        lyricsPointer = null;
      },
      onPointerUp: (event) {
        pointerDown = false;
        _resetControlsTimer();
        final start = dragStart;
        dragStart = null;
        if (start == null || !startedAtTop) return;
        final delta = event.position - start;
        if (delta.dy > 90 && delta.dy > delta.dx.abs() * 1.5) {
          Navigator.of(context).pop();
        }
      },
      onPointerCancel: (_) {
        pointerDown = false;
        dragStart = null;
        _resetControlsTimer();
      },
      onPointerSignal: (_) => _resetControlsTimer(),
      behavior: HitTestBehavior.opaque,
      child: AbsorbPointer(
        absorbing: widget.style == PlayerStyle.classic && !controlsVisible,
        child: switch (widget.style) {
          PlayerStyle.flow => _FlowPlayer(
            music: music,
            controlsVisible: controlsVisible,
            more: showMoreActions,
          ),
          PlayerStyle.duo => _DuoPlayer(
            music: music,
            controlsVisible: controlsVisible,
            more: showMoreActions,
          ),
          PlayerStyle.classic => _standardPlayer(),
        },
      ),
    ),
  );

  Widget _standardPlayer() {
    if (!widget.wideLayout) {
      final pages = PageView(
        controller: mobilePages,
        onPageChanged: (page) {
          mobileLyricsVisible = page == 1;
          _resetControlsTimer();
        },
        children: [
          _mobilePlayer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 24, 30, 0),
            child: Column(
              children: [
                _mobileSongInfo(),
                const SizedBox(height: 16),
                Expanded(
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned.fill(child: _fullLyrics()),
                      _animatedControls(
                        visible: controlsVisible,
                        direction: 1,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: AppGlass(
                            radius: 32,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: _transport(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
      return SafeArea(
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            pages,
            Positioned(
              top: 6,
              child: IgnorePointer(
                child: _animatedControls(
                  visible: controlsVisible,
                  direction: -1,
                  child: ListenableBuilder(
                    listenable: mobilePages,
                    builder: (context, _) {
                      final page = mobilePages.hasClients
                          ? mobilePages.page ?? 0.0
                          : 0.0;
                      final color = Theme.of(context).colorScheme.onSurface;
                      return Row(
                        spacing: 5,
                        children: [
                          for (final (index, weight) in [
                            1 - page,
                            page,
                          ].indexed)
                            Container(
                              key: ValueKey('player_page_bar_$index'),
                              width: 6 + 12 * weight,
                              height: 3.5,
                              decoration: BoxDecoration(
                                color: color.withValues(
                                  alpha: .24 + .52 * weight,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final mediaPadding = MediaQuery.paddingOf(context);
    return SafeArea(
      top: !isDesktop,
      bottom: !isDesktop,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: isDesktop,
        removeBottom: isDesktop,
        child: Column(
          children: [
            _wideHeader(isDesktop ? mediaPadding.top : 0),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    buildWideContent(constraints, mediaPadding.bottom),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _animatedControls({
  required bool visible,
  required Widget child,
  required double direction,
  bool collapse = false,
}) {
  const duration = Duration(milliseconds: 300);
  const curve = Curves.easeInOutCubic;
  final faded = AnimatedOpacity(
    opacity: visible ? 1 : 0,
    duration: duration,
    curve: curve,
    child: child,
  );
  return ClipRect(
    child: IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: collapse
            ? AnimatedAlign(
                alignment: direction < 0
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                heightFactor: visible ? 1 : 0,
                duration: duration,
                curve: curve,
                child: faded,
              )
            : AnimatedSlide(
                offset: visible ? Offset.zero : Offset(0, direction),
                duration: duration,
                curve: curve,
                child: faded,
              ),
      ),
    ),
  );
}
