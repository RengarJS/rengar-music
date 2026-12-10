part of 'mini_player.dart';

enum _PlayerAction { fetchLyrics, sleepTimer }

class _PlayerSheet extends ConsumerStatefulWidget {
  const _PlayerSheet({
    required this.music,
    required this.cover,
    this.wideLayout = false,
  });

  final MusicController music;
  final bool wideLayout;
  final Widget Function(BuildContext, Song, double) cover;

  @override
  ConsumerState<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends ConsumerState<_PlayerSheet> {
  final scrollController = ScrollController();
  Offset? dragStart;
  bool startedAtTop = false;
  int? lyricsPointer;
  bool lyricsExpanded = false;
  final lyricsSize = ValueNotifier<int>(LyricsSizePreference.defaultSize);
  int lyricsSizeRevision = 0;
  late final bool autoHideControls;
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
    autoHideControls = device.isPc;
    isMacOS = device.operatingSystem == 'macos';
    playing =
        music.player.playing &&
        music.player.processingState != ProcessingState.completed;
    if (autoHideControls) {
      if (device.operatingSystem == 'windows') {
        playerWindowPointerActivity.addListener(_resetControlsTimer);
      }
      music.addListener(_bindPlayer);
      _bindPlayer();
    }
    _resetControlsTimer();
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
        music.player.processingState != ProcessingState.completed;
    playerStateSubscription = music.player.playerStateStream.listen((state) {
      final isPlaying =
          state.playing && state.processingState != ProcessingState.completed;
      if (playing == isPlaying) return;
      playing = isPlaying;
      _resetControlsTimer();
    });
    _resetControlsTimer();
  }

  void _setWindowButtonsVisible(bool visible) {
    playerWindowControlsVisible.value = visible;
    if (!isMacOS) return;
    unawaited(
      const MethodChannel('rengar_music/player_window_controls')
          .invokeMethod<void>('setVisible', visible)
          .catchError((_) {}),
    );
  }

  void _resetControlsTimer() {
    if (!autoHideControls) return;
    controlsTimer?.cancel();
    if (autoHideControls) music.removeListener(_bindPlayer);
    if (!controlsVisible && mounted) {
      setState(() => controlsVisible = true);
      _setWindowButtonsVisible(true);
    }
    if (pointerDown || !playing) return;
    controlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && playing) {
        setState(() => controlsVisible = false);
        _setWindowButtonsVisible(false);
      }
    });
  }

  Widget _animatedControls({required Widget child, required double direction}) {
    final visible = !autoHideControls || controlsVisible;
    return ClipRect(
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : Offset(0, direction),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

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
                                AppErrors.report(Exception('设置倍速失败，请重试'));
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
                ValueListenableBuilder<int>(
                  valueListenable: lyricsSize,
                  builder: (context, size, _) => _PlayerMoreRow(
                    icon: Icons.format_size_rounded,
                    title: '歌词大小',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '缩小歌词',
                          onPressed: size > LyricsSizePreference.minSize
                              ? () => _changeLyricsSize(size - 2)
                              : null,
                          icon: const Icon(Icons.remove),
                        ),
                        Text('$size'),
                        IconButton(
                          tooltip: '放大歌词',
                          onPressed: size < LyricsSizePreference.maxSize
                              ? () => _changeLyricsSize(size + 2)
                              : null,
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
    LyricsSizePreference.changes.removeListener(_loadLyricsSize);
    lyricsSize.removeListener(_onLyricsSizeChanged);
    lyricsSize.dispose();
    controlsTimer?.cancel();
    playerStateSubscription?.cancel();
    playerWindowPointerActivity.removeListener(_resetControlsTimer);
    if (!controlsVisible) _setWindowButtonsVisible(true);
    scrollController.dispose();
    super.dispose();
  }

  Widget buildWideContent(BoxConstraints constraints) {
    final contentWidth = (constraints.maxWidth - 60).clamp(0.0, 1120.0);
    final textScaler = MediaQuery.textScalerOf(context);
    double lineHeight(TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: '歌曲', style: style),
        textDirection: Directionality.of(context),
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      return painter.height;
    }

    final titleStyle = Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontWeight: FontWeight.w800);
    final detailsHeight =
        16 +
        lineHeight(titleStyle) +
        4 +
        lineHeight(DefaultTextStyle.of(context).style);
    // The artwork is centered by reserving the same details height above it.
    // Include both copies, the header, and the scroll view padding here.
    final availableCoverHeight =
        constraints.maxHeight - 48 - 24 - 2 * detailsHeight;
    final gap = (contentWidth * .08).clamp(0.0, 48.0);
    final maxCoverWidth = ((contentWidth - gap) * .4).clamp(0.0, 330.0);
    final coverSize = maxCoverWidth.clamp(
      0.0,
      availableCoverHeight.clamp(maxCoverWidth.clamp(0.0, 100.0), 330.0),
    );
    final availableLyricsWidth = (contentWidth - coverSize - gap).clamp(
      0.0,
      double.infinity,
    );
    final anchorWidth = availableLyricsWidth.clamp(0.0, 400.0);
    final leadingSpace = (availableLyricsWidth - anchorWidth) / 2;
    final lyricsWidth = (availableLyricsWidth - leadingSpace).clamp(0.0, 560.0);
    final lyricsHeight = (constraints.maxHeight - 84).clamp(
      160.0,
      double.infinity,
    );
    Widget songDetails() => Column(
      children: [
        const SizedBox(height: 16),
        Text(
          music.current!.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        ),
        const SizedBox(height: 4),
        Text(
          music.current!.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(30, 8, 30, 16),
      child: Column(
        children: [
          _animatedControls(
            direction: -1,
            child: Stack(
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
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Row(
                key: const ValueKey('wide_player_content'),
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: leadingSpace),
                  SizedBox(
                    width: coverSize,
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
                          child: RecordArtwork(
                            key: const ValueKey('record_artwork'),
                            player: music.player,
                            sourceId: music.current!.source,
                            artwork: widget.cover(
                              context,
                              music.current!,
                              coverSize,
                            ),
                          ),
                        ),
                        songDetails(),
                      ],
                    ),
                  ),
                  SizedBox(width: gap),
                  SizedBox(
                    width: lyricsWidth,
                    child: Listener(
                      onPointerDown: (event) => lyricsPointer = event.pointer,
                      child: SizedBox(
                        key: const ValueKey('player_lyrics_area'),
                        height: lyricsHeight,
                        child: music.lyricsLoading
                            ? const Center(child: CircularProgressIndicator())
                            : music.lyrics.isNotEmpty
                            ? ValueListenableBuilder<int>(
                                valueListenable: lyricsSize,
                                builder: (context, size, _) => LyricsView(
                                  key: ObjectKey(music.lyrics),
                                  player: music.player,
                                  lines: music.lyrics,
                                  offset: music.lyricsOffset,
                                  fontSize: size.toDouble(),
                                ),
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
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (_) => _resetControlsTimer(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: (event) {
            pointerDown = true;
            _resetControlsTimer();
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
          child: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (widget.wideLayout) {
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
                          : 82.0 *
                                lyricsSize.value /
                                LyricsSizePreference.defaultSize;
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
                                _animatedControls(
                                  direction: -1,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Semantics(
                                        label: '下滑关闭播放页',
                                        child: Container(
                                          key: const ValueKey(
                                            'player_drag_indicator',
                                          ),
                                          width: 36,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: IconButton(
                                          tooltip: '关闭播放页',
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                          icon: const Icon(
                                            Icons.keyboard_arrow_down_rounded,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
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
                                        duration: const Duration(
                                          milliseconds: 320,
                                        ),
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
                                                    sourceId:
                                                        music.current!.source,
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
                                        duration: const Duration(
                                          milliseconds: 320,
                                        ),
                                        curve: Curves.easeInOutCubic,
                                        top: lyricsExpanded
                                            ? 4
                                            : coverSize + 41,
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
                                                              music
                                                                  .current!
                                                                  .title,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style:
                                                                  Theme.of(
                                                                        context,
                                                                      )
                                                                      .textTheme
                                                                      .bodyLarge!
                                                                      .copyWith(
                                                                        fontSize:
                                                                            16,
                                                                        fontWeight:
                                                                            FontWeight.w800,
                                                                      ),
                                                            ),
                                                            Text(
                                                              music
                                                                  .current!
                                                                  .artist,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      _animatedControls(
                                                        direction: 1,
                                                        child: IconButton(
                                                          tooltip: '收起歌词',
                                                          onPressed: () =>
                                                              setLyricsExpanded(
                                                                false,
                                                              ),
                                                          icon: const Icon(
                                                            Icons
                                                                .close_fullscreen_rounded,
                                                          ),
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
                                                            duration:
                                                                const Duration(
                                                                  milliseconds:
                                                                      320,
                                                                ),
                                                            style:
                                                                Theme.of(
                                                                      context,
                                                                    )
                                                                    .textTheme
                                                                    .bodyLarge!
                                                                    .copyWith(
                                                                      fontSize:
                                                                          lyricsExpanded
                                                                          ? 16
                                                                          : 25,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w800,
                                                                    ),
                                                            child: Text(
                                                              music
                                                                  .current!
                                                                  .title,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              textAlign:
                                                                  TextAlign
                                                                      .start,
                                                            ),
                                                          ),
                                                        ),
                                                        _animatedControls(
                                                          direction: 1,
                                                          child: IconButton(
                                                            tooltip: '展开歌词',
                                                            onPressed: () =>
                                                                setLyricsExpanded(
                                                                  true,
                                                                ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .open_in_full_rounded,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    Text(
                                                      music.current!.artist,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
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
                                              ? ValueListenableBuilder<int>(
                                                  valueListenable: lyricsSize,
                                                  builder: (context, size, _) =>
                                                      LyricsView(
                                                        key: ObjectKey(
                                                          music.lyrics,
                                                        ),
                                                        player: music.player,
                                                        lines: music.lyrics,
                                                        offset:
                                                            music.lyricsOffset,
                                                        fontSize: size
                                                            .toDouble(),
                                                      ),
                                                )
                                              : Semantics(
                                                  button: true,
                                                  label: '展开歌词',
                                                  child: GestureDetector(
                                                    key: const ValueKey(
                                                      'expand_lyrics',
                                                    ),
                                                    behavior:
                                                        HitTestBehavior.opaque,
                                                    onTap: () =>
                                                        setLyricsExpanded(true),
                                                    child: SizedBox(
                                                      width: double.infinity,
                                                      child: ValueListenableBuilder<int>(
                                                        valueListenable:
                                                            lyricsSize,
                                                        builder:
                                                            (
                                                              context,
                                                              size,
                                                              _,
                                                            ) => LyricsPreview(
                                                              player:
                                                                  music.player,
                                                              lines:
                                                                  music.lyrics,
                                                              offset: music
                                                                  .lyricsOffset,
                                                              fontSize: size
                                                                  .toDouble(),
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                )
                                        : music.lyricsError == null ||
                                              music.lyricsError == '暂无歌词' ||
                                              music.lyricsError == '该音源暂不支持歌词'
                                        ? Center(
                                            child: Text(
                                              music.lyricsError ?? '暂无歌词',
                                            ),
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
                            qualityVisible:
                                !autoHideControls || controlsVisible,
                          ),
                          _animatedControls(
                            direction: 1,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(height: 16),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _FavoriteButton(music: music),
                                    IconButton(
                                      tooltip: '下载',
                                      onPressed: () => showSongDownload(
                                        context,
                                        music,
                                        music.current!,
                                      ),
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
                                      icon: const Icon(
                                        Icons.playlist_add_rounded,
                                      ),
                                    ),
                                    if (DesktopLyricsScope.maybeOf(context) !=
                                        null)
                                      const _DesktopLyricsButton(),
                                    IconButton(
                                      tooltip: '更多',
                                      icon: const Icon(Icons.more_vert_rounded),
                                      onPressed: showMoreActions,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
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
                                      icon: const Icon(
                                        Icons.skip_previous_rounded,
                                      ),
                                    ),
                                    StreamBuilder<PlayerState>(
                                      stream: music.player.playerStateStream,
                                      builder: (_, snapshot) => IconButton.filled(
                                        key: const ValueKey(
                                          'player_playback_button',
                                        ),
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
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2.5,
                                                          color: Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                          semanticsLabel:
                                                              'Loading',
                                                        ),
                                                  ),
                                                ),
                                              )
                                            : Icon(
                                                music.playbackError == null &&
                                                        snapshot
                                                                .data
                                                                ?.playing ==
                                                            true &&
                                                        snapshot
                                                                .data
                                                                ?.processingState !=
                                                            ProcessingState
                                                                .completed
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
                                      icon: const Icon(
                                        Icons.queue_music_rounded,
                                      ),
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
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (autoHideControls && !controlsVisible)
          Positioned.fill(
            child: MouseRegion(
              cursor: SystemMouseCursors.none,
              onHover: (_) => _resetControlsTimer(),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => _resetControlsTimer(),
                onPointerSignal: (_) => _resetControlsTimer(),
              ),
            ),
          ),
      ],
    ),
  );
}
