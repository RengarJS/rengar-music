import 'dart:async';

import 'package:amlv/amlv.dart' show LyricLine;
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../core/lyrics.dart';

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
      text: TextSpan(text: content, style: style),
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
    return Text(
      content,
      maxLines: preview ? 1 : null,
      overflow: preview ? TextOverflow.ellipsis : null,
      style: style,
    );
  }
  final wordText = line.words.map((word) => word.text).join();
  final extra = content.substring(wordText.length);
  return Builder(
    builder: (context) {
      final direction = Directionality.of(context);
      final textScaler = MediaQuery.textScalerOf(context);
      return Stack(
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: wordText,
                  style: TextStyle(color: inactiveColor),
                ),
                if (extra.isNotEmpty) TextSpan(text: extra),
              ],
            ),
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
                child: Text(
                  content,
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
  });

  final AudioPlayer player;
  final List<LyricLine> lines;
  final Duration offset;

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
      final colors = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = index; i < widget.lines.length && i < index + 2; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == index ? 8 : 0),
              child: _lyricText(
                line: widget.lines[i],
                position: position,
                active: i == index,
                activeColor: colors.primary,
                inactiveColor: colors.onSurfaceVariant.withValues(alpha: .55),
                fontSize: 20,
                preview: true,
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
  });

  final AudioPlayer player;
  final List<LyricLine> lines;
  final Duration offset;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final AutoScrollController _scrollController = AutoScrollController();
  StreamSubscription<Duration>? _positionSubscription;
  int _index = -1;
  Duration _position = Duration.zero;
  Duration _rawPosition = Duration.zero;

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
    if (changedLine && index >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _index == index && _scrollController.hasClients) {
          unawaited(
            _scrollController.scrollToIndex(
              (index - 2).clamp(0, widget.lines.length - 1),
              preferPosition: AutoScrollPosition.begin,
            ),
          );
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
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => ShaderMask(
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xccffffff)],
            ).createShader(rect),
            blendMode: BlendMode.dstOut,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.only(
                top: 10,
                bottom: constraints.maxHeight * .75,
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
                          var target = widget.lines[i].time - widget.offset;
                          if (target < Duration.zero) target = Duration.zero;
                          final duration = widget.player.duration;
                          if (duration != null && target > duration) {
                            target = duration;
                          }
                          widget.player.seek(target);
                        },
                        child: _lyricText(
                          line: widget.lines[i],
                          position: _position,
                          active: i == _index,
                          activeColor: Theme.of(context).colorScheme.primary,
                          inactiveColor: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant
                              .withValues(alpha: .55),
                          fontSize: 24,
                        ),
                      ),
                    ),
                    if (i != widget.lines.length - 1)
                      const SizedBox(height: 15),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
