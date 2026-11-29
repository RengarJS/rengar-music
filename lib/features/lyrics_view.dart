import 'dart:async';

import 'package:amlv/amlv.dart' show LyricLine, LyricLinesBuilder;
import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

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
              child: Text(
                lines[i].content.split('\n').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: i == index
                      ? colors.onSurface
                      : colors.onSurfaceVariant,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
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
    if (index == _index || !mounted) return;
    setState(() => _index = index);
    if (index >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _index == index && _scrollController.hasClients) {
          unawaited(
            _scrollController.scrollToIndex(
              index,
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
      LyricLinesBuilder(
        controller: _scrollController,
        currentLyricLine: _index,
        lines: widget.lines,
        activeColor: Theme.of(context).colorScheme.onSurface,
        inactiveColor: Theme.of(context).colorScheme.onSurfaceVariant,
        onLineChanged: (int index, String _) {
          widget.player.seek(widget.lines[index].time);
        },
      ),
    ],
  );
}
