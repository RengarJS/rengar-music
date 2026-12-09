import 'dart:async';

import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/lyrics_view.dart';

class _Player extends Fake implements AudioPlayer {
  final positions = StreamController<Duration>.broadcast(sync: true);

  @override
  Duration get position => Duration.zero;

  @override
  Stream<Duration> get positionStream => positions.stream;
}

void main() {
  testWidgets('长歌词高亮切换时歌词区域保持固定宽度和位置', (tester) async {
    final player = _Player();
    addTearDown(player.positions.close);
    final lines = [
      LyricLine(time: Duration.zero, content: '短歌词'),
      LyricLine(
        time: const Duration(seconds: 1),
        content: '这是一句比较长的歌词用于检查切换时的位置',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 500,
              height: 400,
              child: LyricsView(player: player, lines: lines),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollView = find.descendant(
      of: find.byType(LyricsView),
      matching: find.byType(SingleChildScrollView),
    );
    final before = tester.getRect(scrollView);
    expect(before.width, 500);

    player.positions.add(const Duration(seconds: 1));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.getRect(scrollView), before);
    await tester.pumpWidget(const SizedBox());
  });
}
