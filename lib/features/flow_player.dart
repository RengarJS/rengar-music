part of 'mini_player.dart';

class _FlowPlayer extends StatelessWidget {
  const _FlowPlayer({
    required this.music,
    required this.controlsVisible,
    required this.more,
  });
  final bool controlsVisible;
  final MusicController music;
  final VoidCallback more;

  @override
  Widget build(BuildContext context) {
    final song = music.current!;
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          if (box.biggest.isEmpty) return const SizedBox.shrink();
          final size = math.min(w * .28, h * .145);
          final font = math.min(w * .047, h * .044).clamp(14.0, 32.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 550),
                child: SizedBox.expand(
                  key: ValueKey(song.cover),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: 35,
                          sigmaY: 35,
                          tileMode: TileMode.clamp,
                        ),
                        child: _duoCover(song, w),
                      ),
                      const ColoredBox(color: Colors.black38),
                      Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: w,
                          height: h * .59,
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white,
                                Colors.white,
                                Colors.transparent,
                              ],
                              stops: [0, .51, 1],
                            ).createShader(rect),
                            child: _duoCover(song, w),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: h * .40 - font,
                left: w * .05,
                right: w * .05,
                child: StreamBuilder<Duration>(
                  stream: music.player.positionStream,
                  initialData: music.player.position,
                  builder: (context, snapshot) {
                    final lines = music.lyrics;
                    final position =
                        (snapshot.data ?? Duration.zero) + music.lyricsOffset;
                    final i = lines.lastIndexWhere(
                      (line) => line.time <= position,
                    );
                    final title = i < 0
                        ? song.playbackTitle
                        : lines[i].content.split('\n').first;
                    final next = lines.isEmpty
                        ? song.playbackArtist
                        : i + 1 < lines.length
                        ? lines[i + 1].content.split('\n').first
                        : '';
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, .32),
                            end: Offset.zero,
                          ).animate(a),
                          child: child,
                        ),
                      ),
                      child: Column(
                        key: ValueKey((song.id, i, title, next)),
                        children: [
                          for (final active in [true, false])
                            Text(
                              active ? title : next,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: active ? Colors.white : Colors.white70,
                                fontSize: active ? font : font * .78,
                                fontWeight: FontWeight.bold,
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 10),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: math.min(h * .49, size * 3.25),
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    scrollbars: false,
                    dragDevices: {
                      ...ScrollConfiguration.of(context).dragDevices,
                      PointerDeviceKind.mouse,
                    },
                  ),
                  child: Column(
                    verticalDirection: VerticalDirection.up,
                    children: [
                      for (int row = 2; row >= 0; row--)
                        _FlowRow(
                          key: ValueKey((row, size)),
                          music: music,
                          row: row,
                          size: size,
                        ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 30, top: 8),
                    child: _animatedControls(
                      visible: controlsVisible,
                      direction: -1,
                      child: InsetGlassIconButton(
                        tooltip: '关闭播放页',
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(
                          SolarIconsOutline.altArrowDown,
                          size: 24,
                          color: Colors.white,
                          shadows: [Shadow(blurRadius: 6)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 30, top: 8),
                    child: _animatedControls(
                      visible: controlsVisible,
                      direction: -1,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const PlayerOrientationButton(),
                          InsetGlassIconButton(
                            tooltip: '更多',
                            onPressed: more,
                            icon: const Icon(
                              SolarIconsOutline.menuDots,
                              size: 24,
                              color: Colors.white,
                              shadows: [Shadow(blurRadius: 6)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: h * .04),
                    child: _animatedControls(
                      visible: controlsVisible,
                      direction: 1,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(80),
                        child: AppGlass(
                          radius: 24,
                          tint: Colors.black,
                          panel: true,
                          child: Container(
                            width: math.min(
                              w * .92,
                              (w * .60).clamp(300.0, 540.0),
                            ),

                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              children: [
                                ClipOval(child: _duoCover(song, 36)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    song.playbackTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      shadows: [Shadow(blurRadius: 4)],
                                    ),
                                  ),
                                ),
                                ..._playerButtons(music),
                              ],
                            ),
                          ),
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
}

class _FlowRow extends StatefulWidget {
  const _FlowRow({
    super.key,
    required this.music,
    required this.row,
    required this.size,
  });
  final MusicController music;
  final int row;
  final double size;
  @override
  State<_FlowRow> createState() => _FlowRowState();
}

class _FlowRowState extends State<_FlowRow>
    with SingleTickerProviderStateMixin {
  late final scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset:
        (1000 + math.max(0, widget.music.queueIndex) - 1 + widget.row * .35) *
        widget.size,
  );
  Duration previous = Duration.zero;
  bool held = false;
  late final ticker = createTicker((elapsed) {
    final dt = (elapsed - previous).inMicroseconds / 1e6;
    previous = elapsed;
    if (held ||
        dt > .1 ||
        !scroll.hasClients ||
        scroll.position.isScrollingNotifier.value) {
      return;
    }
    scroll.jumpTo(
      scroll.offset + dt * widget.size * (widget.row == 1 ? .16 : .2),
    );
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  @override
  void dispose() {
    ticker.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final songs = music.queue;
    final n = math.max(1, songs.length);
    final columns = (MediaQuery.sizeOf(context).width / widget.size).ceil();
    return SizedBox(
      height: widget.size,
      child: Listener(
        onPointerDown: (_) => held = true,
        onPointerUp: (_) => held = false,
        onPointerCancel: (_) => held = false,
        child: ListView.builder(
          controller: scroll,
          reverse: widget.row == 1,
          clipBehavior: Clip.none,
          scrollDirection: Axis.horizontal,
          itemExtent: widget.size,
          itemBuilder: (context, index) {
            final i = (index - 1000 + widget.row * columns) % n;
            final song = songs.isEmpty ? music.current! : songs[i];
            final active = sameSong(song, music.current!);
            return Semantics(
              label: '${song.playbackTitle} · ${song.playbackArtist}',
              button: true,
              selected: active,
              child: GestureDetector(
                onTap: () =>
                    active ? music.togglePlayback() : music.playQueueIndex(i),
                child: AnimatedScale(
                  scale: active ? 1.0 : .94,
                  duration: const Duration(milliseconds: 320),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (active)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: widget.size * .85,
                          height: widget.size * .44,
                          child: ExcludeSemantics(
                            child: ClipRRect(
                              borderRadius: BorderRadius.vertical(
                                bottom: Radius.circular(widget.size * .08),
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ImageFiltered(
                                    imageFilter: ImageFilter.blur(
                                      sigmaX: 14,
                                      sigmaY: 14,
                                      tileMode: TileMode.clamp,
                                    ),
                                    child: _duoCover(song, widget.size),
                                  ),
                                  Container(
                                    color: Colors.black38,
                                    alignment: Alignment.bottomLeft,
                                    padding: EdgeInsets.all(widget.size * .05),
                                    child: Text(
                                      song.playbackTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: widget.size * .13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(widget.size * .10),
                        child: _duoCover(song, widget.size),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
