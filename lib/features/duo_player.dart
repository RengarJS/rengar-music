part of 'mini_player.dart';

Widget _duoCover(Song song, double size) {
  final url = song.cover;
  final fallback = ColoredBox(
    color: const Color(0xff69566a),
    child: Center(child: Icon(SolarIconsOutline.musicNote2, size: size * .38)),
  );
  return SizedBox.square(
    dimension: size,
    child: url == null || url.isEmpty
        ? fallback
        : Image(
            frameBuilder: artworkFrame,
            image: artworkImageProvider(url),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
  );
}

class _DuoPlayer extends StatelessWidget {
  const _DuoPlayer({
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
    final index = music.queueIndex;
    final playingIndex =
        index >= 0 &&
            index < music.queue.length &&
            sameSong(music.queue[index], song)
        ? index
        : music.queue.indexWhere((item) => sameSong(item, song));
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-.18, -1),
            end: Alignment(.18, 1),
            colors: [
              Color(0xffa16055),
              Color(0xff8d4c48),
              Color(0xffae858d),
              Color(0xffa17784),
            ],
            stops: [0, .45, .60, 1],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;
              final disc = math.min(w * .49, h * .38);
              final discCenter = math.max(disc * .32, w * .35 - disc * .38);
              final font = (math.min(w * .039, h * .033)).clamp(12.0, 32.0);
              return Column(
                children: [
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: !controlsVisible,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned(
                            left: discCenter - disc / 2,
                            top: h * .25 - disc / 2,
                            child: RepaintBoundary(
                              child: _DuoDisc(
                                key: ObjectKey(music.player),
                                music: music,
                                size: disc,
                              ),
                            ),
                          ),
                          Positioned(
                            left: math.max(w * .46, discCenter + disc * .58),
                            right: w * .04,
                            top: 0,
                            bottom: 0,
                            child: music.lyricsLoading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : music.lyrics.isEmpty
                                ? (music.lyricsError != null &&
                                          music.lyricsError != '暂无歌词' &&
                                          music.lyricsError != '未配置歌词来源'
                                      ? Center(
                                          child: RetryRefreshButton(
                                            tooltip: '重新获取歌词',
                                            color: Colors.white,
                                            onPressed: () => music.loadLyrics(
                                              forceRefresh: true,
                                            ),
                                          ),
                                        )
                                      : Center(
                                          child: SingleChildScrollView(
                                            child: EmptyStateView(
                                              icon: SolarIconsOutline.subtitles,
                                              title:
                                                  music.lyricsError == '未配置歌词来源'
                                                  ? '未配置歌词来源'
                                                  : '暂无歌词',
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 16,
                                                    vertical: 16,
                                                  ),
                                            ),
                                          ),
                                        ))
                                : LyricsView(
                                    key: ObjectKey(music.lyrics),
                                    player: music.player,
                                    lines: music.lyrics,
                                    offset: music.lyricsOffset,
                                    fontSize: font,
                                    duo: true,
                                  ),
                          ),
                          Positioned(
                            top: 8,
                            left: 30,
                            child: _animatedControls(
                              visible: controlsVisible,
                              direction: -1,
                              child: InsetGlassIconButton(
                                tooltip: '关闭播放页',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: Icon(
                                  SolarIconsOutline.altArrowDown,
                                  size: 24,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 30,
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
                                      color: Colors.white70,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: RepaintBoundary(
                            child: _DuoFlow(
                              controlsVisible: controlsVisible,
                              playingIndex: playingIndex,
                              music: music,
                            ),
                          ),
                        ),
                        _animatedControls(
                          visible: controlsVisible,
                          direction: 1,
                          child: SizedBox(
                            width: math.min(w, (w * .64).clamp(340.0, 560.0)),
                            child: AppGlass(
                              radius: 22,
                              panel: true,
                              tint: const Color(0xff465879),
                              child: IconButtonTheme(
                                data: IconButtonThemeData(
                                  style:
                                      IconButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        iconSize: 21,
                                        visualDensity: VisualDensity.compact,
                                      ).copyWith(
                                        overlayColor: IconButtonTheme.of(
                                          context,
                                        ).style?.overlayColor,
                                      ),
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Text(
                                        '${song.playbackTitle} · ${song.playbackArtist}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    ..._playerButtons(music),
                                    const SizedBox(width: 6),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: h * .043),
                      ],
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

class _DuoDisc extends StatefulWidget {
  const _DuoDisc({super.key, required this.music, required this.size});
  final MusicController music;
  final double size;
  @override
  State<_DuoDisc> createState() => _DuoDiscState();
}

class _DuoDiscState extends State<_DuoDisc>
    with SingleTickerProviderStateMixin {
  late final rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  );
  late StreamSubscription<PlayerState> subscription;

  void bind() {
    final player = widget.music.player;
    void update(PlayerState state) {
      final playing =
          state.playing && state.processingState == ProcessingState.ready;
      if (playing == rotation.isAnimating) return;
      if (playing) {
        rotation.repeat();
      } else {
        rotation.stop();
      }
    }

    update(PlayerState(player.playing, player.processingState));
    subscription = player.playerStateStream.listen(update);
  }

  @override
  void initState() {
    super.initState();
    bind();
  }

  @override
  void dispose() {
    subscription.cancel();
    rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    turns: rotation,
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                Color(0xffffab76),
                Color(0xffffe4e0),
                Color(0xffffc6b2),
                Color(0xfff79658),
              ],
              stops: [.48, .67, .83, 1],
            ),
            boxShadow: [BoxShadow(color: Color(0x88ff9756), blurRadius: 18)],
          ),
          child: CustomPaint(
            painter: _DuoRing(),
            child: Center(
              child: ClipOval(
                child: _duoCover(widget.music.current!, widget.size * .53),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DuoRing extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final paint = Paint()
      ..color = const Color(0x88fff6f4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .09
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .018);
    for (var k = 0; k < 4; k++) {
      final path = Path();
      for (var i = 0; i <= 240; i++) {
        final a = math.pi * i / 120;
        final d =
            r *
            (.65 +
                k * .058 +
                .04 * math.sin(7 * a + k) +
                .025 * math.cos(19 * a - k) +
                .018 * math.sin(49 * a));
        final x = r + d * math.cos(a);
        final y = r + d * math.sin(a);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_DuoRing oldDelegate) => false;
}

class _DuoFlow extends StatefulWidget {
  const _DuoFlow({
    required this.playingIndex,
    required this.music,
    required this.controlsVisible,
  });
  final bool controlsVisible;
  final int playingIndex;
  final MusicController music;
  @override
  State<_DuoFlow> createState() => _DuoFlowState();
}

class _DuoFlowState extends State<_DuoFlow> with TickerProviderStateMixin {
  late final fold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
    reverseDuration: const Duration(milliseconds: 340),
  );
  MusicController get music => widget.music;
  late final page = AnimationController.unbounded(
    vsync: this,
    value: widget.playingIndex.toDouble(),
  );

  // A song playing outside the queue occupies -1 without shifting queue indices.
  int get first => math.min(0, widget.playingIndex);
  int get last => music.queue.length - 1;

  @override
  void initState() {
    super.initState();
    final target = openIndex;
    if (target > 0) {
      page.value = math.max(0, target - 3).toDouble();
      fold.value = 1;
      const duration = Duration(milliseconds: 620);
      page.animateTo(
        target.toDouble(),
        duration: duration,
        curve: Curves.easeInOutCubic,
      );
      fold.animateBack(0, duration: duration);
    }
  }

  @override
  void didUpdateWidget(_DuoFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playingIndex != oldWidget.playingIndex) {
      settle(widget.playingIndex);
    }
  }

  @override
  void dispose() {
    fold.dispose();
    page.dispose();
    super.dispose();
  }

  late int openIndex = widget.playingIndex;

  void settle(int index) {
    openIndex = index.clamp(first, last);
    fold.reverse();
    page.animateTo(
      openIndex.toDouble(),
      duration: const Duration(milliseconds: 310),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      Song songAt(int index) => index < 0 ? music.current! : music.queue[index];
      final size = math.min(box.maxWidth * .275, box.maxHeight * .61);
      final step = size * .36;
      if (size <= 0) return const SizedBox.shrink();
      // Outside the two central steps the angle and lighting stay fixed.
      // Keep only visible cases, and invalidate on layout or player updates.
      final cases = <(int, bool), Widget>{};
      return Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            final delta = event.scrollDelta;
            settle(
              page.value.round() +
                  (delta.dx != 0 ? delta.dx : delta.dy).sign.toInt(),
            );
          }
        },
        child: GestureDetector(
          key: const ValueKey('duo_flow'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            page.stop();
            fold.stop();
          },
          onHorizontalDragUpdate: (event) {
            final next = (page.value - event.delta.dx / step).clamp(
              first.toDouble(),
              last.toDouble(),
            );
            if (next != page.value && !fold.isAnimating && !fold.isCompleted) {
              fold.forward();
            }
            page.value = next;
          },
          onHorizontalDragEnd: (event) => settle(
            (page.value -
                    (event.velocity.pixelsPerSecond.dx * .06 / step).clamp(
                      -3,
                      3,
                    ))
                .round(),
          ),
          onHorizontalDragCancel: () => settle(page.value.round()),
          child: AnimatedBuilder(
            animation: Listenable.merge([page, fold]),
            builder: (context, _) {
              final center = page.value.clamp(
                first.toDouble(),
                last.toDouble(),
              );
              final selected = center.round();
              final song = songAt(selected);
              final count = (box.maxWidth / (2 * step)).ceil() + 1;
              cases.removeWhere((key, _) => (key.$1 - selected).abs() > count);
              final current = sameSong(music.current!, song);
              final caption = box.maxHeight * .16;
              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.hardEdge,
                children: [
                  for (int n = count; n >= 0; n--)
                    for (final index
                        in (n == 0 ? [selected] : [selected - n, selected + n]))
                      if (index >= first && index <= last)
                        _card(
                          cases,
                          index,
                          songAt(index),
                          index - center,
                          size,
                          box.maxHeight * .45,
                        ),
                  if (!current)
                    Positioned(
                      top: box.maxHeight * .46 + size * .55,
                      width: box.maxWidth * .85,
                      height: caption,
                      child: Opacity(
                        opacity:
                            (1 - fold.value) *
                            (1 - (center - selected).abs() * 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            children: [
                              Text(
                                song.playbackTitle,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                song.playbackArtist,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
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
        ),
      );
    },
  );

  Widget _card(
    Map<(int, bool), Widget> cases,
    int index,
    Song song,
    double delta,
    double size,
    double y,
  ) {
    final d = delta.abs();
    // Hold cases upright during a sweep, then open the selected cover as it settles.
    final side = delta < 0 ? -1.0 : 1.0;
    final closed = Curves.easeInOut.transform(fold.value);
    final spread = d < .5 && index != openIndex
        ? 0.0
        : (1 - closed) * math.cos(d * math.pi).abs();
    final x =
        .36 * d +
        (d > .5 ? .5 * spread : 0) -
        closed * .075 * math.sin(math.pi * d.clamp(0, 1));
    Widget buildCase() => _buildCase(index, song, size, side, d, spread);
    return Positioned(
      key: ValueKey(index),
      top: y - size / 2,
      child: Transform.translate(
        offset: Offset(side * x * size, 0),
        child: d >= 2
            ? cases.putIfAbsent((index, delta < 0), buildCase)
            : buildCase(),
      ),
    );
  }

  Widget _buildCase(
    int index,
    Song song,
    double size,
    double side,
    double d,
    double spread,
  ) {
    final fan = (d / 2).clamp(0.0, 1.0);
    final tilt = math.pi / 2 - .56 * fan;
    final angle = d < .5
        ? tilt * (1 - spread)
        : tilt - (.56 * (1 - fan)) * spread;
    final shade = math.sin(angle);
    final current = sameSong(music.current!, song);
    void tap() {
      if (!current) {
        music.playQueueIndex(index);
        return;
      }
      if (d > .05) {
        settle(index);
        if (music.player.playing) return;
      }
      music.togglePlayback();
    }

    final thickness = size * .08;
    final focus = d < .5 ? spread : 0.0;
    final yaw = side * angle - .24 * focus;
    final face = Matrix4.identity()
      ..setEntry(3, 2, .38 / size)
      // Keep the folded spine centered when the visible cover switches sides.
      ..translateByDouble(
        -side * thickness * shade / 2,
        0,
        thickness * shade,
        1,
      )
      ..rotateY(yaw)
      ..rotateX(-.21 * focus)
      ..rotateZ(-.024 * focus);
    return RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Below this angle the front cover occludes the spine.
          if (side * yaw > .24)
            Positioned(
              left: (size - thickness) / 2,
              top: 0,
              width: thickness,
              height: size,
              child: Transform(
                key: ValueKey('duo_spine_$index'),
                alignment: Alignment.center,
                transform: face.clone()
                  ..translateByDouble(side * size / 2, 0, 0, 1)
                  ..rotateY(-side * math.pi / 2)
                  ..translateByDouble(side * thickness / 2, 0, 0, 1),
                child: GestureDetector(
                  onTap: tap,
                  excludeFromSemantics: true,
                  child: ExcludeSemantics(
                    child: _DuoSpine(song: song, size: size),
                  ),
                ),
              ),
            ),
          Transform(
            key: ValueKey('duo_cover_$index'),
            alignment: Alignment.center,
            transform: face,
            child: Semantics(
              button: true,
              label: '${song.playbackTitle} · ${song.playbackArtist}',
              child: GestureDetector(
                onTap: current && d <= .05 && !widget.controlsVisible
                    ? null
                    : tap,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: .12 + shade * .18,
                            ),
                            blurRadius: size * .055,
                            offset: Offset(
                              side * shade * size * .04,
                              size * .025,
                            ),
                          ),
                        ],
                      ),
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(-side, 0),
                            end: Alignment(side, 0),
                            colors: [
                              Colors.black.withValues(alpha: .36 * shade),
                              Colors.black.withValues(alpha: .08 * shade),
                              Colors.white.withValues(alpha: .16 * shade),
                            ],
                            stops: const [0, .36, 1],
                          ),
                        ),
                        child: _duoCover(song, size),
                      ),
                    ),
                    if (d < .5)
                      Positioned(
                        left: size * .07,
                        bottom: size * .07,
                        child: Opacity(
                          opacity: spread,
                          child: _animatedControls(
                            visible: widget.controlsVisible,
                            direction: 0,
                            child: StreamBuilder<PlayerState>(
                              stream: music.player.playerStateStream,
                              initialData: music.player.playerState,
                              builder: (_, snapshot) {
                                final state = snapshot.requireData;
                                final playing = current && state.playing;
                                if (playing &&
                                    state.processingState ==
                                        ProcessingState.buffering) {
                                  return SizedBox.square(
                                    dimension: size * .18,
                                    child: const CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                      semanticsLabel: '缓冲中',
                                    ),
                                  );
                                }
                                return Icon(
                                  playing
                                      ? SolarIconsBold.pauseCircle
                                      : SolarIconsBold.playCircle,
                                  color: Colors.white,
                                  size: size * .18,
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DuoSpine extends StatelessWidget {
  const _DuoSpine({required this.song, required this.size});
  final Song song;
  final double size;

  Widget _label(String value, {required bool title}) {
    final text = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    final vertical = text.runes.any((r) => r >= 0x2e80);
    final limit = title ? 7 : 5;
    final letters = text.characters;
    final content = vertical
        ? (letters.length > limit ? [...letters.take(limit - 1), '︙'] : letters)
              .join('\n')
        : letters.length > limit * 2
        ? '${letters.take(limit * 2 - 1)}…'
        : text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: RotatedBox(
        quarterTurns: vertical ? 0 : 1,
        child: Text(
          content,
          textAlign: TextAlign.center,
          softWrap: false,
          style: TextStyle(
            fontSize: size * (title ? .065 : .056),
            height: 1.06,
            fontWeight: title ? FontWeight.w700 : FontWeight.w500,
            color: title ? Colors.white : Colors.white70,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xff292f39),
    child: Padding(
      padding: EdgeInsets.symmetric(
        vertical: size * .05,
        horizontal: size * .006,
      ),
      child: Column(
        children: [
          Expanded(flex: 5, child: _label(song.playbackTitle, title: true)),
          if (song.playbackArtist.trim().isNotEmpty) ...[
            SizedBox(height: size * .05),
            Expanded(flex: 3, child: _label(song.playbackArtist, title: false)),
          ],
        ],
      ),
    ),
  );
}
