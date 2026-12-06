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

  test('visibility is restored and native close is saved', () async {
    final music = MusicController(player: SwitchingPlayer());
    final first = DesktopLyrics(music, channel: channel)..start();
    await first.toggle();
    expect(
      (await SharedPreferences.getInstance()).getBool(
        DesktopLyrics.visibilityPreferenceKey,
      ),
      isTrue,
    );
    first.dispose();

    final restored = DesktopLyrics(music, channel: channel)..start();
    await restored.load();
    expect(restored.visible, isTrue);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('closed')),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(restored.visible, isFalse);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        DesktopLyrics.visibilityPreferenceKey,
      ),
      isFalse,
    );
    restored.dispose();

    final hidden = DesktopLyrics(music, channel: channel)..start();
    await hidden.load();
    expect(hidden.visible, isFalse);
    hidden.dispose();
    music.dispose();
  });

  test(
    'user choice during loading takes precedence over saved visibility',
    () async {
      SharedPreferences.setMockInitialValues({
        DesktopLyrics.visibilityPreferenceKey: true,
      });
      final music = MusicController(player: SwitchingPlayer());
      final overlay = DesktopLyrics(music, channel: channel)..start();
      final loading = overlay.load();
      await overlay.toggle();
      await loading;
      expect(overlay.visible, isTrue);
      expect(calls.where((call) => call.method == 'show').length, 1);
      await overlay.toggle();
      expect(
        (await SharedPreferences.getInstance()).getBool(
          DesktopLyrics.visibilityPreferenceKey,
        ),
        isFalse,
      );
      overlay.dispose();
      music.dispose();
    },
  );

  testWidgets('设置和歌词窗口的锁定状态保持同步并在重启后恢复', (tester) async {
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
    await tester.tap(find.text('锁定桌面歌词'));
    await tester.pump();
    expect(overlay.style.locked, isTrue);
    await overlay.toggle();
    expect(
      (calls.firstWhere((call) => call.method == 'setStyle').arguments
          as Map)['locked'],
      isTrue,
    );

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('lockChanged', false),
      ),
      (_) {},
    );
    await tester.pump();
    expect(overlay.style.locked, isFalse);
    expect(
      tester
          .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, '锁定桌面歌词'))
          .value,
      isFalse,
    );

    await tester.tap(find.text('锁定桌面歌词'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    overlay.dispose();
    final restored = DesktopLyrics(music, channel: channel)..start();
    await restored.load();
    expect(restored.style.locked, isTrue);
    expect(restored.visible, isTrue);
    expect(
      (calls.where((call) => call.method == 'setStyle').last.arguments
          as Map)['locked'],
      isTrue,
    );
    restored.dispose();
    music.dispose();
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

  testWidgets('双行左右错开距离支持正负数并保存', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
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
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(overlay.style.horizontalOffset, 14);
    final insetRow = find.widgetWithText(ListTile, '左右错开距离');
    await tester.tap(
      find.descendant(of: insetRow, matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '51');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 0 到 50 之间的整数'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '40');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(overlay.style.horizontalOffset, 40);
    await tester.tap(
      find.descendant(of: insetRow, matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '10');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(overlay.style.horizontalOffset, 10);
    expect((calls.last.arguments as Map)['horizontalOffsetPercent'], 10);
    final slider = find.descendant(of: insetRow, matching: find.byType(Slider));
    await tester.drag(slider, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(overlay.style.horizontalOffset, greaterThan(10));
    final savedInset = overlay.style.horizontalOffset;
    await tester.tap(find.text('单行'));
    await tester.pumpAndSettle();
    expect(find.text('左右错开距离'), findsNothing);
    await tester.tap(find.text('双行'));
    await tester.pumpAndSettle();
    expect(overlay.style.horizontalOffset, savedInset);

    await tester.pump(const Duration(milliseconds: 300));
    final restored = DesktopLyrics(music, channel: channel);
    await restored.load();
    expect(restored.style.horizontalOffset, savedInset);
    await tester.pumpWidget(const SizedBox.shrink());
    restored.dispose();
    overlay.dispose();
    music.dispose();
  });

  test(
    'native font controls update, clamp, and persist the shared style',
    () async {
      final music = MusicController(player: SwitchingPlayer());
      final overlay = DesktopLyrics(music, channel: channel)..start();
      await overlay.toggle();
      Future<void> change(int delta) async {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall('changeFontSize', delta),
              ),
              (_) {},
            );
      }

      await change(1);
      expect(overlay.style.fontSize, 29);
      expect((calls.last.arguments as Map)['fontSize'], 29);
      await change(-1);
      expect(overlay.style.fontSize, 28);
      overlay.updateStyle(overlay.style.copyWith(fontSize: 48));
      await change(1);
      expect(overlay.style.fontSize, 48);
      overlay.updateStyle(overlay.style.copyWith(fontSize: 16));
      await change(-1);
      expect(overlay.style.fontSize, 16);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final restored = DesktopLyrics(music, channel: channel);
      await restored.load();
      expect(restored.style.fontSize, 16);
      restored.dispose();
      overlay.dispose();
      music.dispose();
    },
  );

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
    expect(find.byKey(const ValueKey('desktop_lyrics_off')), findsOneWidget);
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
    expect(find.byKey(const ValueKey('desktop_lyrics_off')), findsNothing);
    expect(
      find.descendant(
        of: playerPage,
        matching: find.byKey(const ValueKey('desktop_lyrics_on')),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭桌面歌词'), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop_lyrics_on')), findsOneWidget);
    await tester.tap(find.byTooltip('关闭桌面歌词'));
    await tester.pumpAndSettle();
    expect(overlay.visible, isFalse);
    expect(find.byKey(const ValueKey('desktop_lyrics_off')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    overlay.dispose();
    music.dispose();
  });
}
