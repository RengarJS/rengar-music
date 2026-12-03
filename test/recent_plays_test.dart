import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/home.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_test.dart' show FakePlayer, UnavailableAudioCache;

Song recentSong(String id, {String? url}) => Song(
  id: id,
  title: '歌曲$id',
  artist: '歌手',
  source: 'test',
  url: url ?? 'https://example.com/$id.mp3',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('播放记录按最近播放去重并持久化，失败的歌曲不记录', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final a = recentSong('a');
    final b = recentSong('b');
    await music.play(a);
    await music.play(b);
    await music.play(a);
    await music.play(recentSong('bad', url: 'file:///bad'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(music.recentPlays.map((song) => song.id), ['a', 'b']);

    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(restored.recentPlays.map((song) => song.id), ['a', 'b']);
    expect(restored.recentPlays.first.title, '歌曲a');
    music.dispose();
    restored.dispose();
  });

  testWidgets('我的页面可进入最近播放，展示空状态和已播放歌曲', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    final theme = AppThemeController();
    await music.initialize();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicControllerOverrideProvider.overrideWithValue(music)],
        child: MaterialApp(home: MusicHome(themeController: theme)),
      ),
    );
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);
    await tester.tap(find.text('最近播放'));
    await tester.pumpAndSettle();
    expect(find.text('还没有播放记录，去听听喜欢的音乐吧。'), findsOneWidget);
    await music.play(recentSong('a'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('歌曲  1'), findsOneWidget);
    expect(find.text('歌曲a'), findsWidgets);
    expect(find.text('播放全部'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
    theme.dispose();
  });

  testWidgets('最近播放标题随滚动缩小并居中，返回顶部后恢复', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    final theme = AppThemeController();
    await music.initialize();
    for (var i = 0; i < 12; i++) {
      await music.play(recentSong('$i'));
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicControllerOverrideProvider.overrideWithValue(music)],
        child: MaterialApp(home: MusicHome(themeController: theme)),
      ),
    );
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('最近播放'));
    await tester.pumpAndSettle();

    final title = find.text('最近播放');
    final initialPosition = tester.getTopLeft(title);
    expect(tester.widget<Text>(title).style!.fontSize, 30);

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -32));
    await tester.pump();
    expect(
      tester.widget<Text>(title).style!.fontSize,
      inExclusiveRange(20, 30),
    );
    expect(tester.getTopLeft(title).dx, greaterThan(initialPosition.dx));

    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).style!.fontSize, 20);
    expect(
      tester.getCenter(title).dx,
      closeTo(
        tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
        1,
      ),
    );
    expect(tester.getTopLeft(title).dy, lessThan(initialPosition.dy));

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).style!.fontSize, 30);
    expect(tester.getTopLeft(title).dx, closeTo(initialPosition.dx, 1));
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
    theme.dispose();
  });

  test('听歌排行累计次数、按次数及最近播放排序并持久化', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final a = recentSong('a');
    final b = recentSong('b');
    await music.play(a);
    await music.play(b);
    await music.play(a);
    await music.play(recentSong('bad', url: 'file:///bad'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(music.playRanking.map((entry) => entry.song.id), ['a', 'b']);
    expect(music.playRanking.map((entry) => entry.count), [2, 1]);

    await music.play(b);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(music.playRanking.map((entry) => entry.song.id), ['b', 'a']);
    await music.togglePlayback();
    await music.togglePlayback();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(music.playRanking.first.count, 2);

    music.setPlaybackMode(PlaybackMode.repeatOne);
    player.states.add(ProcessingState.completed);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(music.playRanking.first.count, 3);

    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(restored.playRanking.map((entry) => entry.count), [3, 2]);
    expect(restored.playRanking.first.song.title, '歌曲b');
    music.dispose();
    restored.dispose();
  });

  testWidgets('听歌排行单击加入播放列表、双击播放并飞向对应按钮', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    final theme = AppThemeController();
    await music.initialize();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicControllerOverrideProvider.overrideWithValue(music),
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.mobile,
              operatingSystem: 'test',
              operatingSystemVersion: 'test',
            ),
          ),
        ],
        child: MaterialApp(home: MusicHome(themeController: theme)),
      ),
    );
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('听歌排行'));
    await tester.pumpAndSettle();
    expect(find.text('你的排行还在等待第一首歌'), findsOneWidget);
    await music.play(recentSong('a'));
    await music.play(recentSong('b'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 次'), findsNWidgets(2));
    await tester.tap(find.text('歌曲a').first);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(music.queue.map((song) => song.id), ['b', 'a']);
    expect(music.current?.id, 'b');
    final flight = find.byKey(const ValueKey('queue_add_flight'));
    expect(flight, findsOneWidget);
    final queueTarget = tester.getCenter(find.byTooltip('播放列表'));
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - queueTarget).distance, lessThan(3));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    await tester.tap(find.text('歌曲a').first);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲a').first);
    await tester.pump();
    await tester.pump();
    expect(flight, findsOneWidget);
    final playbackTarget = tester.getCenter(
      find.byKey(const ValueKey('mini_playback_animation_target')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - playbackTarget).distance, lessThan(3));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(music.current?.id, 'a');
    expect(music.playRanking.first.count, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
    theme.dispose();
  });

  testWidgets('平板和电脑的最近播放与排行随窗口宽度切换列数', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    final theme = AppThemeController();
    await music.initialize();
    await music.play(recentSong('a'));
    await music.play(recentSong('b'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicControllerOverrideProvider.overrideWithValue(music),
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.pad,
              operatingSystem: 'test',
              operatingSystemVersion: 'test',
            ),
          ),
        ],
        child: MaterialApp(home: MusicHome(themeController: theme)),
      ),
    );
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('最近播放'));
    await tester.pumpAndSettle();

    void checkColumns(bool twoColumns) {
      final a = tester.getTopLeft(find.text('歌曲a').first);
      final b = tester.getTopLeft(find.text('歌曲b').first);
      expect((a.dy - b.dy).abs() < 1, twoColumns);
    }

    checkColumns(true);
    tester.view.physicalSize = const Size(700, 900);
    await tester.pumpAndSettle();
    checkColumns(false);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('听歌排行'));
    await tester.pumpAndSettle();
    checkColumns(false);
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    checkColumns(true);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
    theme.dispose();
  });
}
