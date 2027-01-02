import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../core/lyrics.dart';

Color _inactiveLyricColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  final tinted = Color.lerp(colors.onSurfaceVariant, colors.primary, .2)!;
  return Color.lerp(tinted, colors.surface, .55)!;
}

TextSpan _lyricSpan(String content, TextStyle style) {
  final split = content.indexOf('\n');
  if (split < 0) return TextSpan(text: content, style: style);
  return TextSpan(
    text: content.substring(0, split),
    style: style,
    children: [
      TextSpan(
        text: content.substring(split),
        style: TextStyle(
          fontSize: style.fontSize! * .7,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );
}

class _LyricFillClipper extends CustomClipper<Path> {
  _LyricFillClipper({
    required this.line,
    required this.content,
    required this.position,
    required this.style,
    required this.direction,
    required this.textScaler,
    required this.preview,
  });

  final TimedLyricLine line;
  final String content;
  final Duration position;
  final TextStyle style;
  final TextDirection direction;
  final TextScaler textScaler;
  final bool preview;

  @override
  Path getClip(Size size) {
    final painter = TextPainter(
      text: _lyricSpan(content, style),
      textDirection: direction,
      textScaler: textScaler,
      maxLines: preview ? 1 : null,
      ellipsis: preview ? '…' : null,
    )..layout(maxWidth: size.width);
    final path = Path();
    var start = 0;
    for (var i = 0; i < line.words.length; i++) {
      final word = line.words[i];
      final end = start + word.text.length;
      final nextTime = i + 1 < line.words.length
          ? line.words[i + 1].time
          : null;
      final endTime =
          word.endTime ??
          nextTime ??
          (word.time + const Duration(milliseconds: 300));
      final duration = (endTime - word.time).inMicroseconds;
      final progress = duration <= 0
          ? (position >= word.time ? 1.0 : 0.0)
          : ((position - word.time).inMicroseconds / duration).clamp(0.0, 1.0);
      if (progress > 0) {
        final boxes = painter.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        );
        final width = boxes.fold<double>(
          0,
          (sum, box) => sum + box.toRect().width,
        );
        var remaining = width * progress;
        for (final box in boxes) {
          final rect = box.toRect();
          final filled = remaining.clamp(0.0, rect.width);
          if (filled > 0) {
            path.addRect(
              Rect.fromLTWH(
                box.direction == TextDirection.rtl
                    ? rect.right - filled
                    : rect.left,
                rect.top,
                filled,
                rect.height,
              ),
            );
          }
          remaining -= filled;
        }
      }
      start = end;
    }
    painter.dispose();
    return path;
  }

  @override
  bool shouldReclip(_LyricFillClipper oldClipper) =>
      line != oldClipper.line ||
      position != oldClipper.position ||
      content != oldClipper.content ||
      style != oldClipper.style ||
      direction != oldClipper.direction ||
      textScaler != oldClipper.textScaler ||
      preview != oldClipper.preview;
}

Widget _lyricText({
  required LyricLine line,
  required Duration position,
  required bool active,
  required Color activeColor,
  required Color inactiveColor,
  required double fontSize,
  bool preview = false,
}) {
  final content = preview ? line.content.split('\n').first : line.content;
  final style = TextStyle(
    color: active ? activeColor : inactiveColor,
    fontSize: fontSize,
    fontWeight: FontWeight.w700,
  );
  if (!active ||
      line is! TimedLyricLine ||
      (preview && line.words.any((word) => word.text.contains('\n')))) {
    return Text.rich(
      _lyricSpan(content, style),
      maxLines: preview ? 1 : null,
      overflow: preview ? TextOverflow.ellipsis : null,
      style: style,
    );
  }
  return Builder(
    builder: (context) {
      final direction = Directionality.of(context);
      final textScaler = MediaQuery.textScalerOf(context);
      return Stack(
        children: [
          Text.rich(
            _lyricSpan(content, style.copyWith(color: inactiveColor)),
            maxLines: preview ? 1 : null,
            overflow: preview ? TextOverflow.ellipsis : null,
            style: style,
          ),
          Positioned.fill(
            child: ExcludeSemantics(
              child: ClipPath(
                key: const ValueKey('lyric_highlight_clip'),
                clipper: _LyricFillClipper(
                  line: line,
                  content: content,
                  position: position,
                  style: DefaultTextStyle.of(context).style.merge(style),
                  direction: direction,
                  textScaler: textScaler,
                  preview: preview,
                ),
                child: Text.rich(
                  _lyricSpan(content, style),
                  maxLines: preview ? 1 : null,
                  overflow: preview ? TextOverflow.ellipsis : null,
                  style: style,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class LyricsPreview extends StatefulWidget {
  const LyricsPreview({
    super.key,
    required this.player,
    required this.lines,
    this.offset = Duration.zero,
    this.fontSize = 24,
  });

  final AudioPlayer player;
  final List<LyricLine> lines;
  final Duration offset;
  final double fontSize;

  @override
  State<LyricsPreview> createState() => _LyricsPreviewState();
}

class _LyricsPreviewState extends State<LyricsPreview> {
  late Stream<Duration> _positions;

  @override
  void initState() {
    super.initState();
    _positions = _lyricPositions(widget.player, widget.lines);
  }

  @override
  void didUpdateWidget(LyricsPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player || oldWidget.lines != widget.lines) {
      _positions = _lyricPositions(widget.player, widget.lines);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: _positions,
    initialData: widget.player.position,
    builder: (context, snapshot) {
      final position = (snapshot.data ?? Duration.zero) + widget.offset;
      var index = 0;
      for (var i = 0; i < widget.lines.length; i++) {
        if (widget.lines[i].time > position) break;
        index = i;
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = index; i < widget.lines.length && i < index + 2; i++)
            Padding(
              key: ValueKey('preview_$i'),
              padding: EdgeInsets.only(bottom: i == index ? 8 : 0),
              child: AnimatedScale(
                scale: i == index ? 1.25 : 1,
                alignment: Alignment.centerLeft,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                child: _lyricText(
                  line: widget.lines[i],
                  position: position,
                  active: i == index,
                  activeColor: Theme.of(context).colorScheme.primary,
                  inactiveColor: _inactiveLyricColor(context),
                  fontSize: widget.fontSize * 20 / 24,
                  preview: true,
                ),
              ),
            ),
        ],
      );
    },
  );
}

Stream<Duration> _lyricPositions(AudioPlayer player, List<LyricLine> lines) {
  if (!lines.any((line) => line is TimedLyricLine)) {
    return player.positionStream;
  }
  return Stream.multi((events) {
    final subscription = player.positionStream.listen(
      events.add,
      onError: events.addError,
    );
    final timer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (player.playing) events.add(player.position);
    });
    events.onCancel = () {
      timer.cancel();
      return subscription.cancel();
    };
  });
}

class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.player,
    required this.lines,
    this.offset = Duration.zero,
    this.fontSize = 24,
    this.duo = false,
    this.floatingControls = false,
  });

  final AudioPlayer player;
  final List<LyricLine> lines;
  final Duration offset;
  final double fontSize;
  final bool duo;
  final bool floatingControls;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final AutoScrollController _scrollController = AutoScrollController();
  StreamSubscription<Duration>? _positionSubscription;
  int _index = -1;
  Duration _position = Duration.zero;
  Duration _rawPosition = Duration.zero;
  bool _autoScrolling = false;
  int _scrollGeneration = 0;
  bool _userInteractedSinceLineChange = false;

  void _recenterLineAfterResize(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _index == index &&
          !_userInteractedSinceLineChange &&
          _scrollController.hasClients) {
        unawaited(_scrollToLine(index));
      }
    });
  }

  Future<void> _scrollToLine(int index) async {
    final generation = ++_scrollGeneration;
    setState(() => _autoScrolling = true);
    try {
      await _scrollController.scrollToIndex(
        index,
        preferPosition: AutoScrollPosition.middle,
      );
    } finally {
      if (mounted && generation == _scrollGeneration) {
        setState(() => _autoScrolling = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _positionSubscription = _lyricPositions(
      widget.player,
      widget.lines,
    ).listen(_updatePosition);
    _updatePosition(widget.player.position);
  }

  @override
  void didUpdateWidget(LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player || oldWidget.lines != widget.lines) {
      _positionSubscription?.cancel();
      _index = -1;
      _positionSubscription = _lyricPositions(
        widget.player,
        widget.lines,
      ).listen(_updatePosition);
      _updatePosition(widget.player.position);
    } else if (oldWidget.offset != widget.offset) {
      _updatePosition(_rawPosition);
    }
  }

  void _updatePosition(Duration rawPosition) {
    _rawPosition = rawPosition;
    final position = rawPosition + widget.offset;
    var index = -1;
    for (var i = 0; i < widget.lines.length; i++) {
      if (widget.lines[i].time > position) break;
      index = i;
    }
    if (!mounted) return;
    final changedLine = index != _index;
    if (!changedLine && (index < 0 || widget.lines[index] is! TimedLyricLine)) {
      return;
    }
    setState(() {
      _index = index;
      _position = position;
    });
    if (changedLine) _userInteractedSinceLineChange = false;
    if (changedLine && index >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _index == index && _scrollController.hasClients) {
          unawaited(_scrollToLine(index));
        }
      });
    }
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: widget.floatingControls
                  ? const [.04, .3, .84, 1]
                  : const [.04, .3, .7, .96],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: ScrollbarTheme(
                data: ScrollbarTheme.of(context).copyWith(
                  thumbColor: _autoScrolling
                      ? const WidgetStatePropertyAll(Colors.transparent)
                      : null,
                  trackColor: _autoScrolling
                      ? const WidgetStatePropertyAll(Colors.transparent)
                      : null,
                ),
                child: Scrollbar(
                  controller: _scrollController,
                  notificationPredicate: (notification) =>
                      !_autoScrolling && notification.depth == 0,
                  child: Listener(
                    onPointerDown: (_) => _userInteractedSinceLineChange = true,
                    onPointerSignal: (_) =>
                        _userInteractedSinceLineChange = true,
                    child: NotificationListener<UserScrollNotification>(
                      onNotification: (notification) {
                        if (notification.direction != ScrollDirection.idle) {
                          _userInteractedSinceLineChange = true;
                        }
                        return false;
                      },
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        padding: EdgeInsets.symmetric(
                          vertical: constraints.maxHeight / 2,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < widget.lines.length; i++) ...[
                              AutoScrollTag(
                                controller: _scrollController,
                                index: i,
                                key: ValueKey(i),
                                child: GestureDetector(
                                  onTap: () {
                                    var target =
                                        widget.lines[i].time - widget.offset;
                                    if (target < Duration.zero) {
                                      target = Duration.zero;
                                    }
                                    final duration = widget.player.duration;
                                    if (duration != null &&
                                        duration > Duration.zero &&
                                        target > duration) {
                                      target = duration;
                                    }
                                    widget.player.seek(target);
                                  },
                                  child: TweenAnimationBuilder<double>(
                                    tween: Tween(
                                      end: widget.duo
                                          ? widget.fontSize
                                          : widget.fontSize *
                                                (i == _index ? 1.25 : 1),
                                    ),
                                    duration: const Duration(milliseconds: 350),
                                    curve: Curves.easeOutCubic,
                                    onEnd: () {
                                      if (i == _index) {
                                        _recenterLineAfterResize(i);
                                      }
                                    },
                                    builder: (context, fontSize, child) =>
                                        _lyricText(
                                          line: widget.lines[i],
                                          position: _position,
                                          active: i == _index,
                                          activeColor: widget.duo
                                              ? const Color(0xffffcf89)
                                              : Theme.of(context)
                                                    .colorScheme
                                                    .primary,
                                          inactiveColor: widget.duo
                                              ? Colors.white70
                                              : _inactiveLyricColor(context),
                                          fontSize: fontSize,
                                        ),
                                  ),
                                ),
                              ),
                              if (i != widget.lines.length - 1)
                                SizedBox(
                                  height: widget.duo
                                      ? widget.fontSize * .55
                                      : 15,
                                ),
                            ],
                          ],
                        ),
                      ),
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
}
