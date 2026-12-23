part of 'mini_player.dart';

Widget _duoCover(Song song, double size) {
  final url = song.cover;
  final fallback = ColoredBox(
    color: const Color(0xff69566a),
    child: Center(child: Icon(Icons.music_note_rounded, size: size * .38)),
  );
  return SizedBox.square(
    dimension: size,
    child: url == null || url.isEmpty
        ? fallback
        : Image(
            image: artworkImageProvider(url),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
  );
}

class _DuoPlayer extends StatelessWidget {
  const _DuoPlayer({required this.music});
  final MusicController music;

  @override
  Widget build(BuildContext context) {
    final song = music.current!;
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
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned(
                          left: discCenter - disc / 2,
                          top: h * .25 - disc / 2,
                          child: _DuoDisc(
                            key: ObjectKey(music.player),
                            music: music,
                            size: disc,
                          ),
                        ),
                        Positioned(
                          left: math.max(w * .46, discCenter + disc * .58),
                          right: w * .04,
                          top: 0,
                          bottom: 0,
                          child: music.lyricsLoading
                              ? const Center(child: CircularProgressIndicator())
                              : music.lyrics.isEmpty
                              ? const Center(
                                  child: Text(
                                    '暂无歌词',
                                    style: TextStyle(color: Colors.white70),
                                  ),
                                )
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
                          top: 0,
                          left: 0,
                          child: IconButton(
                            tooltip: '关闭播放页',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _DuoFlow(
                            key: ValueKey(music.queueIndex),
                            music: music,
                          ),
                        ),
                        SizedBox(
                          width: math.min(w, (w * .64).clamp(340.0, 560.0)),
                          child: DecoratedBox(
                            decoration: const ShapeDecoration(
                              color: Color(0xb3465879),
                              shape: StadiumBorder(),
                            ),
                            child: IconButtonTheme(
                              data: IconButtonThemeData(
                                style: IconButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  iconSize: 21,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => showPlaybackQueue(
                                        context,
                                        music,
                                        initialIndex: music.queueIndex,
                                      ),
                                      child: Text(
                                        '${song.title} · ${song.artist}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  _FavoriteButton(music: music),
                                  IconButton(
                                    tooltip: '上一首',
                                    onPressed: music.canSkipTracks
                                        ? music.previousTrack
                                        : null,
                                    icon: const Icon(
                                      Icons.skip_previous_rounded,
                                    ),
                                  ),
                                  _PlaybackButton(music),
                                  IconButton(
                                    tooltip: '下一首',
                                    onPressed: music.canSkipTracks
                                        ? music.nextTrack
                                        : null,
                                    icon: const Icon(Icons.skip_next_rounded),
                                  ),
                                  const SizedBox(width: 6),
                                ],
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
  const _DuoFlow({super.key, required this.music});
  final MusicController music;
  @override
  State<_DuoFlow> createState() => _DuoFlowState();
}

class _DuoFlowState extends State<_DuoFlow>
    with SingleTickerProviderStateMixin {
  MusicController get music => widget.music;
  late final page = AnimationController.unbounded(
    vsync: this,
    value: math.max(0, music.queueIndex).toDouble(),
  );

  @override
  void dispose() {
    page.dispose();
    super.dispose();
  }

  void settle(int index) {
    page.animateTo(
      index.clamp(0, math.max(0, music.queue.length - 1)).toDouble(),
      duration: const Duration(milliseconds: 310),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final songs = music.queue.isEmpty ? [music.current!] : music.queue;
      final size = math.min(box.maxWidth * .275, box.maxHeight * .61);
      final step = size * .36;
      if (size <= 0) return const SizedBox.shrink();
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
          onHorizontalDragStart: (_) => page.stop(),
          onHorizontalDragUpdate: (event) =>
              page.value = (page.value - event.delta.dx / step).clamp(
                0.0,
                songs.length - 1.0,
              ),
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
            animation: page,
            builder: (context, _) {
              final center = page.value.clamp(0.0, songs.length - 1.0);
              final selected = center.round();
              final song = songs[selected];
              final count = (box.maxWidth / (2 * step)).ceil() + 1;
              final current = sameSong(music.current!, song);
              final caption = box.maxHeight * .16;
              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.hardEdge,
                children: [
                  for (int n = count; n >= 0; n--)
                    for (final index
                        in (n == 0 ? [selected] : [selected - n, selected + n]))
                      if (index >= 0 && index < songs.length)
                        _card(
                          index,
                          songs[index],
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
                        opacity: 1 - (center - selected).abs() * 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            children: [
                              Text(
                                song.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                song.artist,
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

  Widget _card(int index, Song song, double delta, double size, double y) {
    final d = delta.abs();
    // At the midpoint both covers turn edge-on before opening into the side stacks.
    final angle = d < .5 ? d * 2.93 : 1.465 - .43 * ((d - .5) * 2).clamp(0, 1);
    final opening = math.cos(d * math.pi).abs();
    final x = .36 * d + (d > .5 ? .5 * opening : 0);
    final current = sameSong(music.current!, song);
    void tap() {
      if (d > .05) {
        settle(index);
      } else if (current) {
        music.togglePlayback();
      } else {
        music.playQueueIndex(index);
      }
    }

    return Positioned(
      key: ValueKey(index),
      top: y - size / 2,
      child: Transform.translate(
        offset: Offset(delta.sign * x * size, 0),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .26 / size)
            ..rotateY(delta.sign * angle),
          child: Semantics(
            button: true,
            label: '${song.title} · ${song.artist}',
            child: GestureDetector(
              onTap: tap,
              child: Stack(
                children: [
                  _duoCover(song, size),
                  if (d < .5)
                    Positioned(
                      left: size * .07,
                      bottom: size * .07,
                      child: Opacity(
                        opacity: 1 - d * 2,
                        child: StreamBuilder<PlayerState>(
                          stream: music.player.playerStateStream,
                          builder: (_, state) => Icon(
                            current &&
                                    (state.data?.playing ??
                                        music.player.playing)
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_fill,
                            color: Colors.white,
                            size: size * .18,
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
    );
  }
}
