import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';

import 'playback_test.dart' show SwitchingPlayer;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/desktop_lyrics');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('overlay follows seeks, lyric offset, loading and visibility', () async {
    final player = SwitchingPlayer();
    final music = MusicController(player: player)
      ..current = Song(
        id: '1',
        title: '歌曲',
        artist: '',
        source: 'test',
        sourceId: 'test',
        url: '',
        raw: const {},
      )
      ..lyrics = [
        LyricLine(time: const Duration(seconds: 1), content: '第一句'),
        LyricLine(
          time: const Duration(seconds: 2),
          content: '第二句\nTranslation',
        ),
      ];
    final overlay = DesktopLyrics(music, channel: channel)..start();
    await overlay.toggle();
    expect(overlay.visible, isTrue);
    expect(calls.map((call) => call.method), ['show', 'setText']);
    expect((calls.last.arguments as Map)['text'], '歌曲');

    player.currentPosition = const Duration(milliseconds: 1500);
    player.playbackPositions.add(player.currentPosition);
    await Future<void>.delayed(Duration.zero);
    expect((calls.last.arguments as Map)['text'], '第一句');

    music.adjustLyricsOffset(5);
    expect((calls.last.arguments as Map)['text'], '第二句\nTranslation');
    player.currentPosition = Duration.zero;
    player.playbackPositions.add(player.currentPosition);
    await Future<void>.delayed(Duration.zero);
    expect((calls.last.arguments as Map)['text'], '歌曲');

    music.lyricsLoading = true;
    music.adjustLyricsOffset(0);
    expect((calls.last.arguments as Map)['text'], '正在加载歌词…');
    await overlay.toggle();
    expect(overlay.visible, isFalse);
    expect(calls.last.method, 'hide');
    overlay.dispose();
    music.dispose();
  });
}
