import 'dart:async';

import 'package:amlv/amlv.dart' show LyricLine;
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../core/lyrics.dart';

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
  final extra = content.substring(
    line.words.map((word) => word.text).join().length,
  );
  return Text.rich(
    TextSpan(
      children: [
        for (final word in line.words)
          TextSpan(
            text: word.text,
            style: TextStyle(
              color: position >= word.time ? activeColor : inactiveColor,
            ),
          ),
        if (extra.isNotEmpty) TextSpan(text: extra),
      ],
    ),
    maxLines: preview ? 1 : null,
    overflow: preview ? TextOverflow.ellipsis : null,
    style: style,
  );
}

class LyricsPreview extends StatelessWidget {
  const LyricsPreview({super.key, required this.player, required this.lines});

  final AudioPlayer player;
  final List<LyricLine> lines;

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: player.positionStream,
    initialData: player.position,
    builder: (context, snapshot) {
      final position = snapshot.data ?? Duration.zero;
      var index = 0;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].time > position) break;
        index = i;
      }
      final colors = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = index; i < lines.length && i < index + 2; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == index ? 8 : 0),
              child: _lyricText(
                line: lines[i],
                position: position,
                active: i == index,
                activeColor: colors.primary,
                inactiveColor: colors.onSurfaceVariant,
                fontSize: 20,
                preview: true,
              ),
            ),
        ],
      );
    },
  );
}

class LyricsView extends StatefulWidget {
  const LyricsView({super.key, required this.player, required this.lines});

  final AudioPlayer player;
  final List<LyricLine> lines;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final AutoScrollController _scrollController = AutoScrollController();
  StreamSubscription<Duration>? _positionSubscription;
  int _index = -1;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    _positionSubscription = widget.player.positionStream.listen(
      _updatePosition,
    );
    _updatePosition(widget.player.position);
  }

  void _updatePosition(Duration position) {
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
        child: ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.white],
          ).createShader(rect),
          blendMode: BlendMode.dstOut,
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < widget.lines.length; i++) ...[
                  AutoScrollTag(
                    controller: _scrollController,
                    index: i,
                    key: ValueKey(i),
                    child: GestureDetector(
                      onTap: () => widget.player.seek(widget.lines[i].time),
                      child: _lyricText(
                        line: widget.lines[i],
                        position: _position,
                        active: i == _index,
                        activeColor: Theme.of(context).colorScheme.primary,
                        inactiveColor: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant,
                        fontSize: 24,
                      ),
                    ),
                  ),
                  if (i != widget.lines.length - 1) const SizedBox(height: 15),
                ],
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
