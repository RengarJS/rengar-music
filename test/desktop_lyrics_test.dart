import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/desktop_lyrics_settings.dart';

import 'playback_test.dart' show SwitchingPlayer;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/desktop_lyrics');
  final calls = <MethodCall>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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
    expect(calls.map((call) => call.method), ['setStyle', 'show', 'setText']);
    expect((calls.last.arguments as Map)['text'], '歌曲');
    expect((calls.last.arguments as Map)['lineIndex'], -1);

    player.currentPosition = const Duration(milliseconds: 1500);
    player.playbackPositions.add(player.currentPosition);
    await Future<void>.delayed(Duration.zero);
    expect((calls.last.arguments as Map)['text'], '第一句');
    expect((calls.last.arguments as Map)['next'], '第二句');
    expect((calls.last.arguments as Map)['lineIndex'], 0);

    music.adjustLyricsOffset(5);
    expect((calls.last.arguments as Map)['text'], '第二句');
    expect((calls.last.arguments as Map)['lineIndex'], 1);
    player.currentPosition = Duration.zero;
    player.playbackPositions.add(player.currentPosition);
    await Future<void>.delayed(Duration.zero);
    expect((calls.last.arguments as Map)['text'], '歌曲');

    music.lyricsLoading = true;
    music.adjustLyricsOffset(0);
    expect((calls.last.arguments as Map)['text'], '正在加载歌词…');
    expect((calls.last.arguments as Map)['lineIndex'], isNull);
    await overlay.toggle();
    expect(overlay.visible, isFalse);
    expect(calls.last.method, 'hide');
    overlay.dispose();
    music.dispose();
  });

  test(
    'word timing, next line, saved style and native close stay in sync',
    () async {
      final player = SwitchingPlayer();
      final music = MusicController(player: player)
        ..current = const Song(id: '1', title: '歌曲', artist: '', source: 'test')
        ..lyrics = [
          TimedLyricLine(
            time: Duration.zero,
            content: '你好',
            words: [
              const TimedLyricWord(
                text: '你',
                time: Duration.zero,
                endTime: Duration(seconds: 1),
              ),
              const TimedLyricWord(
                text: '好',
                time: Duration(seconds: 1),
                endTime: Duration(seconds: 2),
              ),
            ],
          ),
          LyricLine(time: const Duration(seconds: 3), content: '下一句'),
        ];
      final overlay = DesktopLyrics(music, channel: channel)..start();
      overlay.updateStyle(
        overlay.style.copyWith(
          fontSize: 36,
          lineCount: 1,
          backgroundOpacity: .5,
          textColor: 0xffff0000,
        ),
      );
      await overlay.toggle();
      final style =
          calls.firstWhere((call) => call.method == 'setStyle').arguments
              as Map;
      expect(style['fontSize'], 36.0);
      expect(style['backgroundOpacity'], .5);
      player.currentPosition = const Duration(milliseconds: 500);
      player.playbackPositions.add(player.currentPosition);
      await Future<void>.delayed(Duration.zero);
      final payload = calls.last.arguments as Map;
      expect(payload['next'], '下一句');
      expect((payload['segments'] as List).first['progress'], .5);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('closed'),
        ),
        (_) {},
      );
      expect(overlay.visible, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final restored = DesktopLyrics(music, channel: channel);
      await restored.load();
      expect(restored.style.fontSize, 36);
      expect(restored.style.lineCount, 1);
      expect(restored.style.backgroundOpacity, .5);
      restored.dispose();
      overlay.dispose();
      music.dispose();
    },
  );

  testWidgets('settings update the visible overlay immediately', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(player: SwitchingPlayer());
    final overlay = DesktopLyrics(music, channel: channel)..start();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DesktopLyricsSettings(lyrics: overlay),
          ),
        ),
      ),
    );
    expect(overlay.style.backgroundOpacity, 0);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(overlay.visible, true);
    await tester.tap(find.text('单行'));
    await tester.pumpAndSettle();
    expect(overlay.style.lineCount, 1);
    expect((calls.last.arguments as Map)['lineCount'], 1);
    await tester.tap(find.text('字体颜色'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '123ABC');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(overlay.style.textColor, 0xff123abc);
    expect((calls.last.arguments as Map)['textColor'], 0xff123abc);
    await tester.pumpWidget(const SizedBox.shrink());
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
