import 'dart:async';

import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:rengar_music/features/lyrics_view.dart';

class _Player extends Fake implements AudioPlayer {
  final positions = StreamController<Duration>.broadcast(sync: true);
  Duration? reportedDuration;
  Duration? soughtPosition;

  @override
  Duration? get duration => reportedDuration;

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    soughtPosition = position;
  }

  @override
  Duration get position => Duration.zero;

  @override
  bool get playing => false;

  @override
  Stream<Duration> get positionStream => positions.stream;
}

void main() {
  testWidgets('逐字歌词根据词时间推进高亮并支持回退', (tester) async {
    final player = _Player();
    addTearDown(player.positions.close);
    final lines = parsePluginLyrics({
      'lines': [
        {
          'startTimeMs': 0,
          'text': '你好',
          'translation': 'Hello',
          'words': [
            {'text': '你', 'startTimeMs': 0, 'endTimeMs': 400},
            {'text': '好', 'startTimeMs': 400, 'endTimeMs': 800},
          ],
        },
      ],
    });
    expect(lines.single, isA<TimedLyricLine>());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsView(player: player, lines: lines),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final clip = find.byKey(const ValueKey('lyric_highlight_clip'));
    Future<double> highlightWidth(int ms) async {
      player.positions.add(Duration(milliseconds: ms));
      await tester.pumpAndSettle();
      return tester
          .widget<ClipPath>(clip)
          .clipper!
          .getClip(tester.getSize(clip))
          .getBounds()
          .width;
    }

    expect(await highlightWidth(0), 0);
    final halfWord = await highlightWidth(200);
    final firstWord = await highlightWidth(400);
    final secondWord = await highlightWidth(600);
    expect(halfWord, greaterThan(0));
    expect(firstWord, greaterThan(halfWord));
    expect(secondWord, greaterThan(firstWord));
    expect(await highlightWidth(200), closeTo(halfWord, .01));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('零时长不会把歌词跳转位置限制到开头', (tester) async {
    final player = _Player()..reportedDuration = Duration.zero;
    addTearDown(player.positions.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsView(
            player: player,
            lines: [
              LyricLine(time: Duration.zero, content: '开头'),
              LyricLine(time: const Duration(seconds: 20), content: '第二句'),
            ],
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('第二句'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二句'));
    expect(player.soughtPosition, const Duration(seconds: 20));
    player.reportedDuration = const Duration(seconds: 10);
    await tester.tap(find.text('第二句'));
    expect(player.soughtPosition, const Duration(seconds: 10));
    await tester.pumpWidget(const SizedBox());
  });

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
