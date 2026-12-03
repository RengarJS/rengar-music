import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';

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

  testWidgets('desktop lyric controls share their icon and state', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final music = MusicController(player: SwitchingPlayer())
      ..current = const Song(
        id: '1',
        title: '测试歌曲',
        artist: '歌手',
        source: 'test',
      );
    final overlay = DesktopLyrics(music, channel: channel)..start();
    await tester.pumpWidget(
      DesktopLyricsScope(
        controller: overlay,
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music, wideLayout: true)),
        ),
      ),
    );
    expect(find.byTooltip('打开桌面歌词'), findsOneWidget);
    expect(find.text('词'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('desktop_lyrics_disabled_slash')),
      findsOneWidget,
    );
    await tester.tap(find.text('测试歌曲'));
    await tester.pumpAndSettle();
    final playerPage = find.byKey(const ValueKey('player_page'));
    final playerButton = find.descendant(
      of: playerPage,
      matching: find.byTooltip('打开桌面歌词'),
    );
    expect(playerButton, findsOneWidget);
    expect(
      tester.getCenter(playerButton).dx,
      greaterThan(tester.getCenter(find.byTooltip('添加到歌单')).dx),
    );
    expect(
      tester.getCenter(playerButton).dx,
      lessThan(tester.getCenter(find.byTooltip('更多')).dx),
    );
    await tester.tap(playerButton);
    await tester.pumpAndSettle();
    expect(overlay.visible, isTrue);
    expect(
      find.byKey(const ValueKey('desktop_lyrics_disabled_slash')),
      findsNothing,
    );
    expect(
      find.descendant(of: playerPage, matching: find.text('词')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭桌面歌词'), findsOneWidget);
    expect(find.text('词'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭桌面歌词'));
    await tester.pumpAndSettle();
    expect(overlay.visible, isFalse);
    expect(
      find.byKey(const ValueKey('desktop_lyrics_disabled_slash')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    overlay.dispose();
    music.dispose();
  });
}
