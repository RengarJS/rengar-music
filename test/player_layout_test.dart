import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/widgets/paged_scroll_view.dart';

import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/lyrics_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  _Player({this.playing = false, this.processingState = ProcessingState.idle});

  final states = StreamController<PlayerState>.broadcast(sync: true);
  @override
  bool playing;
  @override
  ProcessingState processingState;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Duration? duration;

  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Duration get position => Duration.zero;
  @override
  Stream<Duration> get bufferedPositionStream => const Stream.empty();
  @override
  Duration get bufferedPosition => Duration.zero;
  @override
  Stream<double> get volumeStream => const Stream.empty();
  @override
  double volume = 1;
  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  @override
  Stream<double> get speedStream => const Stream.empty();
  @override
  double get speed => 1;
  @override
  Future<void> dispose() async => states.close();
}

class _Music extends MusicController {
  _Music(this.testPlayer) : super(player: testPlayer);

  _Player testPlayer;
  @override
  AudioPlayer get player => testPlayer;

  void replacePlayer(_Player player) {
    testPlayer = player;
    notifyListeners();
  }
}

class _SwipeMusic extends _Music {
  _SwipeMusic() : super(_Player()) {
    current = first;
  }

  static const first = Song(id: '1', title: '甲', artist: '歌手', source: 'test');
  static const second = Song(id: '2', title: '乙', artist: '歌手', source: 'test');

  @override
  bool get canSkipTracks => true;

  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {
    queueIndex = index;
    current = queue[index];
    notifyListeners();
  }

  @override
  Future<void> nextTrack({bool automatic = false}) async {
    resolvingSong = second;
    notifyListeners();
  }

  @override
  Future<void> previousTrack() async {
    resolvingSong = null;
    current = first;
    notifyListeners();
  }
}

void main() {
  testWidgets('Duo 滑动复用远端封面，切歌后展开新封面', (tester) async {
    SharedPreferences.setMockInitialValues({});
    DuoMode.style.value = PlayerStyle.duo;
    addTearDown(() => DuoMode.style.value = PlayerStyle.classic);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.reset);
    final music = _SwipeMusic()
      ..queue = [
        _SwipeMusic.first,
        for (var i = 2; i <= 30; i++)
          Song(id: '$i', title: '歌曲$i', artist: '歌手', source: 'test'),
      ]
      ..queueIndex = 0;
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music, wideLayout: true)),
        ),
      ),
    );
    await tester.tap(find.text('甲'));
    await tester.pumpAndSettle();
    final flow = find.byKey(const ValueKey('duo_flow'));
    final cover = find.byKey(const ValueKey('duo_cover_6'));
    final gesture = await tester.startGesture(tester.getCenter(flow));
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    final initial = tester.widget<Transform>(cover);
    final x = tester.getCenter(cover).dx;
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getCenter(cover).dx, lessThan(x));
    expect(tester.widget<Transform>(cover), same(initial));
    await gesture.moveBy(const Offset(300, 0));
    await tester.pumpAndSettle();
    final step = tester.getSize(cover).width * .36;
    final spine = find.byKey(const ValueKey('duo_spine_1'));
    await gesture.moveBy(Offset(1 - step, 0));
    await tester.pump();
    for (final dx in [-2.0, 2.0]) {
      final before = tester.getCenter(spine).dx;
      await gesture.moveBy(Offset(dx, 0));
      await tester.pump();
      expect((tester.getCenter(spine).dx - before).abs(), lessThan(3));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await music.playQueueIndex(6);
    await tester.pumpAndSettle();
    expect(tester.getCenter(cover).dx, closeTo(tester.getCenter(flow).dx, .01));
    expect(find.byKey(const ValueKey('duo_spine_6')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final type in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
    testWidgets('流动 $type 展示歌词和三排可切歌的封面', (tester) async {
      SharedPreferences.setMockInitialValues({});
      DuoMode.style.value = PlayerStyle.flow;
      addTearDown(() => DuoMode.style.value = PlayerStyle.classic);
      final music = _SwipeMusic()
        ..lyrics = [LyricLine(time: Duration.zero, content: '测试歌词')]
        ..queue = [_SwipeMusic.first, _SwipeMusic.second]
        ..queueIndex = 0;
      addTearDown(music.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = switch (type) {
        DeviceType.mobile => const Size(375, 812),
        DeviceType.pad => const Size(760, 960),
        _ => const Size(1280, 720),
      };
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MusicMiniPlayer(
                music: music,
                wideLayout: type != DeviceType.mobile,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('甲'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('测试歌词'), findsOneWidget);
      expect(find.byType(ListView), findsNWidgets(3));
      final close = find.byTooltip('关闭播放页');
      final previous = find.byTooltip('上一首');
      music.testPlayer.states.add(PlayerState(true, ProcessingState.ready));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 350));
      expect(close.hitTestable(), findsNothing);
      expect(previous.hitTestable(), findsNothing);
      await tester.tapAt(const Offset(120, 110));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(close.hitTestable(), findsOneWidget);
      expect(previous.hitTestable(), findsOneWidget);
      final row = find.byType(ListView).last;
      final controller = tester.widget<ListView>(row).controller!;
      final before = controller.offset;
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.offset, greaterThan(before));
      await tester.drag(row, const Offset(-90, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(controller.offset, greaterThan(before + 40));
      await tester.tap(find.bySemanticsLabel('乙 · 歌手').hitTestable().first);
      await tester.pump();
      expect(music.current, _SwipeMusic.second);
      await tester.tap(find.byTooltip('上一首'));
      await tester.pump();
      expect(music.current, _SwipeMusic.first);
      final previousRect = tester.getRect(previous);
      await tester.tap(find.byTooltip('下一首'));
      await tester.pump();
      expect(music.resolvingSong, _SwipeMusic.second);
      expect(tester.getRect(previous), previousRect);
      music.testPlayer.states.add(PlayerState(false, ProcessingState.ready));
      music.resolvingSong = null;
      await music.playQueueIndex(1);
      await tester.pump();
      expect(tester.getRect(previous), previousRect);
      await tester.tap(find.byTooltip('关闭播放页'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byKey(const ValueKey('player_page')), findsNothing);
    });
    testWidgets('Duo $type 横滑只浏览，单击封面或侧边播放，关闭恢复原页', (tester) async {
      SharedPreferences.setMockInitialValues({});
      DuoMode.style.value = PlayerStyle.duo;
      addTearDown(() => DuoMode.style.value = PlayerStyle.classic);
      final music = _SwipeMusic()
        ..lyrics = [LyricLine(time: Duration.zero, content: '测试歌词')]
        ..queue = [
          const Song(id: '0', title: '前一首', artist: '歌手', source: 'test'),
          _SwipeMusic.first,
          _SwipeMusic.second,
        ]
        ..queueIndex = 1;
      addTearDown(music.dispose);
      final wide = type != DeviceType.mobile;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = switch (type) {
        DeviceType.mobile => const Size(375, 812),
        DeviceType.pad => const Size(760, 960),
        _ => const Size(480, 340),
      };
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MusicMiniPlayer(music: music, wideLayout: wide),
            ),
          ),
        ),
      );
      await tester.tap(find.text('甲'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final flow = find.byKey(const ValueKey('duo_flow'));
      final playing = find.byKey(const ValueKey('duo_cover_1'));
      expect(
        tester.getCenter(playing).dx,
        greaterThan(tester.getCenter(flow).dx),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(playing).dx,
        closeTo(tester.getCenter(flow).dx, .01),
      );
      await tester.tap(find.text('甲 · 歌手'));
      await tester.pumpAndSettle();
      expect(find.text('播放列表 (3)'), findsNothing);
      expect(
        tester.getSize(find.byType(LyricsView)).width,
        greaterThan(tester.view.physicalSize.width * .4),
      );
      final player = music.testPlayer;
      final button = find.byTooltip('关闭播放页');
      final fade = find
          .ancestor(of: button, matching: find.byType(AnimatedOpacity))
          .first;
      double opacity() => tester.widget<AnimatedOpacity>(fade).opacity;
      final bar = find.text('甲 · 歌手');
      final duoClosePosition = tester.getCenter(button);
      final topY = duoClosePosition.dy;
      final bottomY = tester.getCenter(bar).dy;
      player.states.add(PlayerState(true, ProcessingState.ready));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 4999));
      expect(opacity(), 1);
      await tester.pump(const Duration(milliseconds: 1));
      expect(opacity(), 0);
      await tester.pump(const Duration(milliseconds: 150));
      final halfway = tester.getCenter(button).dy;
      expect(halfway, lessThan(topY));
      expect(tester.getCenter(bar).dy, greaterThan(bottomY));
      await tester.pump(const Duration(milliseconds: 150));
      final hiddenY = tester.getCenter(button).dy;
      expect(hiddenY, lessThan(halfway));
      final touch = await tester.startGesture(tester.getCenter(playing));
      await tester.pump();
      expect(opacity(), 1);
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getCenter(button).dy, inExclusiveRange(hiddenY, topY));
      await tester.pump(const Duration(seconds: 6));
      expect(tester.getCenter(button).dy, closeTo(topY, .01));
      expect(opacity(), 1);
      await touch.up();
      await tester.pump(const Duration(seconds: 5));
      expect(opacity(), 0);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(flow));
      await tester.pump();
      expect(opacity(), 1);
      await mouse.removePointer();
      await tester.pump(const Duration(seconds: 5));
      expect(opacity(), 0);
      player.states.add(PlayerState(true, ProcessingState.buffering));
      await tester.pump();
      expect(opacity(), 1);
      player.states.add(PlayerState(false, ProcessingState.ready));
      await tester.pumpAndSettle();
      final spine = find.byKey(const ValueKey('duo_spine_2'));
      final edge = tester.getSize(spine);
      expect(edge.width / edge.height, closeTo(.08, .001));
      expect(
        find.descendant(of: spine, matching: find.text('乙')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: spine, matching: find.text('歌\n手')),
        findsOneWidget,
      );
      final gesture = await tester.startGesture(tester.getCenter(flow));
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final cover = find.byKey(const ValueKey('duo_cover_2'));
      double facing() => tester.widget<Transform>(cover).transform.entry(0, 0);
      expect(facing().abs(), lessThan(.25));
      await gesture.up();
      await tester.pumpAndSettle();
      final face = tester.widget<Transform>(cover).transform;
      expect(facing(), inInclusiveRange(.95, .99));
      expect(face.entry(3, 0), greaterThan(0));
      expect(face.entry(3, 1), lessThan(0));
      expect(spine, findsNothing);
      expect(find.text('乙'), findsOneWidget);
      expect(music.current, _SwipeMusic.first);
      await tester.tap(flow);
      await tester.pumpAndSettle();
      expect(music.queueIndex, 2);
      await tester.tap(playing);
      expect(music.current, _SwipeMusic.first);
      await tester.pumpAndSettle();
      player.states.add(PlayerState(true, ProcessingState.ready));
      await tester.pump(const Duration(seconds: 6));
      expect(opacity(), 0);
      await tester.tap(
        find.descendant(of: spine, matching: find.byType(GestureDetector)),
      );
      expect(music.current, _SwipeMusic.second);
      player.states.add(PlayerState(false, ProcessingState.ready));
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(cover).dx,
        closeTo(tester.getCenter(flow).dx, .01),
      );
      await tester.tap(playing);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭播放页'));
      await tester.pumpAndSettle();
      await DuoMode.save(PlayerStyle.classic);
      await tester.tap(find.text('甲'));
      await tester.pumpAndSettle();
      expect(flow, findsNothing);
      expect(tester.getCenter(button), duoClosePosition);
      expect(find.byKey(const ValueKey('player_page')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final wide in [false, true]) {
    testWidgets('列表从悬浮播放器下方滚过，末项完整可见 wide=$wide', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final music = _SwipeMusic();
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: MusicPageScaffold(
              music: music,
              wideLayout: wide,
              body: PagedScrollView(
                loading: false,
                failed: false,
                onLoadMore: null,
                slivers: [
                  SliverList.builder(
                    itemCount: 30,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 60, child: Text('行$i')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final player = find.byType(MusicMiniPlayer);
      final top = tester.getTopLeft(player).dy;
      expect(
        tester.getBottomLeft(find.byType(PagedScrollView)).dy,
        greaterThan(top),
      );
      expect(tester.getBottomLeft(find.text('行9')).dy, greaterThan(top));
      await tester.drag(find.byType(PagedScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(player).dy, top);
      expect(tester.getBottomLeft(find.text('行29')).dy, lessThanOrEqualTo(top));
    });
  }

  testWidgets('播放暂停向上切换，加载中断动画，完成后恢复播放键', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final player = _Player();
    final music = _Music(player)..current = _SwipeMusic.first;
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music)),
        ),
      ),
    );
    final play = find.byIcon(SolarIconsBold.play);
    final pause = find.byIcon(SolarIconsBold.pause);
    final y = tester.getCenter(play).dy;
    player.states.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getCenter(play).dy, lessThan(y));
    expect(tester.getCenter(pause).dy, greaterThan(y));
    player.states.add(PlayerState(true, ProcessingState.loading));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(play, findsNothing);
    expect(pause, findsNothing);
    player.states.add(PlayerState(true, ProcessingState.completed));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.getCenter(play).dy, y);
  });

  testWidgets('迷你播放器左右滑动时新旧歌曲同向移动', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final music = _SwipeMusic();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: music,
              builder: (_, _) => MusicMiniPlayer(music: music),
            ),
          ),
        ),
      ),
    );
    for (final (from, to, dx) in [('甲', '乙', -120.0), ('乙', '甲', 120.0)]) {
      final start = tester.getTopLeft(find.text(from)).dx;
      await tester.drag(find.text(from), Offset(dx, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(
        (tester.getTopLeft(find.text(from)).dx - start) * dx,
        greaterThan(0),
      );
      expect((tester.getTopLeft(find.text(to)).dx - start) * dx, lessThan(0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(from), findsNothing);
      expect(tester.getTopLeft(find.text(to)).dx, start);
    }
  });

  testWidgets('桌面播放页在播放器重建后暂停时显示操作按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final oldPlayer = _Player(
      playing: true,
      processingState: ProcessingState.ready,
    );
    final newPlayer = _Player();
    final music = _Music(
      oldPlayer,
    )..current = const Song(id: '1', title: '歌名', artist: '歌手', source: 'test');
    addTearDown(() async {
      music.dispose();
      await newPlayer.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.pc,
              operatingSystem: 'test',
              operatingSystemVersion: '',
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music, wideLayout: true)),
        ),
      ),
    );
    await tester.tap(find.text('歌名'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 6));
    expect(playerWindowControlsVisible.value, isFalse);

    addTearDown(() => DuoMode.buttons.value = DuoMode.defaults);
    DuoMode.buttons.value = (enabled: false, seconds: 2);
    await tester.pump(const Duration(seconds: 6));
    expect(playerWindowControlsVisible.value, isTrue);
    DuoMode.buttons.value = (enabled: true, seconds: 2);
    await tester.pump(const Duration(seconds: 2));
    expect(playerWindowControlsVisible.value, isFalse);

    music.replacePlayer(newPlayer);
    await tester.pump();
    expect(playerWindowControlsVisible.value, isTrue);

    newPlayer.states.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(playerWindowControlsVisible.value, isFalse);
    newPlayer.states.add(PlayerState(false, ProcessingState.ready));
    await tester.pump();
    expect(playerWindowControlsVisible.value, isTrue);

    final button = find.byKey(const ValueKey('player_playback_button'));
    final y = tester.getCenter(button).dy;
    await tester.pump(const Duration(milliseconds: 100));
    Finder inside(Finder finder) =>
        find.descendant(of: button, matching: finder);
    expect(
      tester.getCenter(inside(find.byIcon(SolarIconsBold.pause))).dy,
      lessThan(y),
    );
    expect(
      tester.getCenter(inside(find.byIcon(SolarIconsBold.play))).dy,
      greaterThan(y),
    );

    for (final state in [
      ProcessingState.idle,
      ProcessingState.loading,
      ProcessingState.buffering,
      ProcessingState.completed,
    ]) {
      newPlayer.states.add(PlayerState(true, ProcessingState.ready));
      await tester.pump(const Duration(seconds: 6));
      expect(playerWindowControlsVisible.value, isFalse);
      newPlayer.states.add(PlayerState(true, state));
      await tester.pump();
      expect(playerWindowControlsVisible.value, isTrue);
      if (state == ProcessingState.loading) {
        expect(inside(find.byType(CircularProgressIndicator)), findsOneWidget);
        expect(tester.widget<IconButton>(button).onPressed, isNull);
      }
      await tester.pump(const Duration(seconds: 6));
      expect(playerWindowControlsVisible.value, isTrue);
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('桌面播放页按钮隐藏时高度过渡占满，恢复时动画还原', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 720);
    addTearDown(tester.view.reset);
    final player = _Player();
    final music = _Music(player)
      ..current = const Song(id: '1', title: '歌名', artist: '歌手', source: 'test')
      ..lyrics = [LyricLine(time: Duration.zero, content: '第一行')];
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.pc,
              operatingSystem: 'macos',
              operatingSystemVersion: '',
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music, wideLayout: true)),
        ),
      ),
    );
    await tester.tap(find.text('歌名'));
    await tester.pumpAndSettle();

    final lyrics = find.byKey(const ValueKey('player_lyrics_area'));
    final visibleRect = tester.getRect(lyrics);
    expect(visibleRect.top, greaterThan(0));
    expect(visibleRect.bottom, closeTo(720, .01));
    expect(visibleRect.height, lessThan(720));

    player.states.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(playerWindowControlsVisible.value, isFalse);

    await tester.pump(const Duration(milliseconds: 150));
    final hidingRect = tester.getRect(lyrics);
    expect(hidingRect.height, inExclusiveRange(visibleRect.height, 720));
    expect(hidingRect.top, inExclusiveRange(0, visibleRect.top));
    expect(hidingRect.bottom, closeTo(720, .01));

    await tester.pump(const Duration(milliseconds: 200));
    final hiddenRect = tester.getRect(lyrics);
    expect(hiddenRect.top, closeTo(0, .01));
    expect(hiddenRect.bottom, closeTo(720, .01));
    expect(hiddenRect.height, closeTo(720, .01));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(const Offset(200, 200));
    await tester.pump();
    expect(playerWindowControlsVisible.value, isTrue);

    await tester.pump(const Duration(milliseconds: 150));
    final showingRect = tester.getRect(lyrics);
    expect(showingRect.height, inExclusiveRange(visibleRect.height, 720));
    expect(showingRect.top, inExclusiveRange(0, visibleRect.top));
    expect(showingRect.bottom, closeTo(720, .01));

    await tester.pump(const Duration(milliseconds: 200));
    final restoredRect = tester.getRect(lyrics);
    expect(restoredRect.top, closeTo(visibleRect.top, .01));
    expect(restoredRect.bottom, closeTo(visibleRect.bottom, .01));
    expect(restoredRect.height, closeTo(visibleRect.height, .01));

    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('更多中的歌词大小即时生效并在重新打开后保留', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final music = MusicController(player: _Player())
      ..current = const Song(id: '1', title: '歌名', artist: '歌手', source: 'test')
      ..lyrics = [LyricLine(time: Duration.zero, content: '歌词')];
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music, wideLayout: true)),
        ),
      ),
    );
    await tester.tap(find.text('歌名'));
    await tester.pumpAndSettle();
    expect(tester.widget<LyricsView>(find.byType(LyricsView)).fontSize, 24);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('放大歌词'));
    await tester.pumpAndSettle();
    expect(tester.widget<LyricsView>(find.byType(LyricsView)).fontSize, 26);
    expect(
      (await SharedPreferences.getInstance()).getString('lyrics_font_size'),
      '26',
    );
    Navigator.of(tester.element(find.text('歌词大小'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌名'));
    await tester.pumpAndSettle();
    expect(tester.widget<LyricsView>(find.byType(LyricsView)).fontSize, 26);
  });
  for (final type in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
    testWidgets('$type 播放页布局和音量弹窗', (tester) async {
      final wide = type != DeviceType.mobile;
      tester.view.physicalSize = wide
          ? const Size(640, 480)
          : const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = _Player()..duration = const Duration(minutes: 4);
      final music = MusicController(player: player)
        ..current = const Song(
          id: '1',
          title: '歌名',
          artist: '歌手',
          source: 'test',
        );
      if (!wide) {
        music.lyrics = [
          LyricLine(time: Duration.zero, content: '第一行'),
          LyricLine(time: const Duration(seconds: 4), content: '第二行'),
        ];
      }
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: MusicMiniPlayer(music: music, wideLayout: wide),
                ),
              ),
            ),
          ),
        ),
      );
      if (wide) expect(find.byTooltip('上一首'), findsOneWidget);
      if (wide) expect(find.byTooltip('下一首'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final page = find.byKey(const ValueKey('player_page'));
      final miniY = type == DeviceType.pc
          ? tester.getTopLeft(find.byType(MusicMiniPlayer)).dy
          : null;
      await tester.tap(find.text('歌名'));
      if (miniY != null) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getTopLeft(page).dy, inExclusiveRange(0, 480));
      }
      await tester.pumpAndSettle();
      if (miniY != null) {
        expect(tester.getTopLeft(page).dy, 0);
        expect(
          tester.getCenter(find.byType(Slider)).dy,
          closeTo(miniY - 20, 1),
        );
      }
      expect(
        find.byKey(const ValueKey('wide_player_content')),
        wide ? findsOneWidget : findsNothing,
      );
      if (type != DeviceType.pc) {
        if (!wide) {
          expect(
            find.ancestor(
              of: find.byType(Slider),
              matching: find.byType(AppGlass),
            ),
            findsNothing,
          );
          expect(find.byTooltip('下载'), findsOneWidget);
          expect(find.byTooltip('添加到歌单'), findsOneWidget);
        }
        final button = find.byTooltip('调节音量');
        final rect = tester.getRect(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final popup = tester.getRect(
          find.byKey(const ValueKey('volume_popup')),
        );
        expect(popup.width, lessThan(popup.height));
        expect(popup.overlaps(rect), isFalse);
        if (!wide) {
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
          expect(find.byTooltip('展开歌词'), findsNothing);
          final firstBar = find.byKey(const ValueKey('player_page_bar_0'));
          expect(tester.getSize(firstBar).width, 22);
          await tester.tapAt(tester.getCenter(find.byType(LyricsPreview)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.getSize(firstBar).width, inExclusiveRange(10, 22));
          await tester.pumpAndSettle();
          expect(find.byType(LyricsView), findsOneWidget);
          expect(find.text('歌名').hitTestable(), findsOneWidget);
          expect(find.text('歌手').hitTestable(), findsOneWidget);
          expect(tester.getSize(firstBar).width, 10);
          expect(find.byTooltip('关闭播放页'), findsNothing);
          expect(find.byKey(const ValueKey('player_cover')), findsNothing);
          final bar = find.ancestor(
            of: find.byKey(const ValueKey('player_playback_button')),
            matching: find.byType(AppGlass),
          );
          expect(
            tester
                .getRect(bar)
                .overlaps(tester.getRect(find.byType(LyricsView))),
            isTrue,
          );
          final button = find.byKey(const ValueKey('player_playback_button'));
          player.states.add(PlayerState(true, ProcessingState.ready));
          await tester.pump(const Duration(seconds: 5));
          await tester.pump(const Duration(milliseconds: 300));
          expect(button.hitTestable(), findsNothing);
          await tester.tapAt(tester.getCenter(find.byType(LyricsView)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(button.hitTestable(), findsOneWidget);
          player.states.add(PlayerState(false, ProcessingState.ready));
          await tester.pump(const Duration(seconds: 6));
          expect(button.hitTestable(), findsOneWidget);
          await tester.drag(find.byType(LyricsView), const Offset(310, 0));
          await tester.pumpAndSettle();
          expect(find.byType(LyricsPreview), findsOneWidget);
          await tester.drag(
            find.byKey(const ValueKey('player_cover')),
            const Offset(-310, 0),
          );
          await tester.pumpAndSettle();
          expect(find.byType(LyricsView), findsOneWidget);
          return;
        }
      }
      final cover = tester.getRect(find.byKey(const ValueKey('player_cover')));
      final lyrics = tester.getRect(
        find.byKey(const ValueKey('player_lyrics_area')),
      );
      expect(cover.right, lessThan(lyrics.left));
      final play = tester.getCenter(
        find.byKey(const ValueKey('player_playback_button')),
      );
      if (type == DeviceType.pad) {
        expect(play.dx, closeTo(320, 1));
        expect(play.dy, greaterThan(cover.bottom));
        expect(play.dy, lessThan(480));
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        for (final size in const [Size(834, 1210), Size(1210, 834)]) {
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          final button = find.byKey(const ValueKey('player_playback_button'));
          expect(
            tester
                .widget<IconButton>(
                  find.widgetWithIcon(
                    IconButton,
                    SolarIconsOutline.downloadMinimalistic,
                  ),
                )
                .onPressed,
            isNull,
          );
          final row = tester.getCenter(find.byTooltip('调节音量')).dy;
          expect(row, tester.getCenter(button).dy);
          final glass = find.ancestor(
            of: button,
            matching: find.byType(AppGlass),
          );
          expect(
            tester
                .getRect(glass)
                .overlaps(
                  tester.getRect(
                    find.byKey(const ValueKey("player_lyrics_area")),
                  ),
                ),
            isTrue,
          );
          final like = tester.getCenter(find.byTooltip('喜欢').hitTestable());
          expect(like.dy, tester.getCenter(button).dy);
          final more = tester.getCenter(find.byTooltip('更多'));
          expect((like.dx + more.dx) / 2, closeTo(size.width / 2, 1));
          expect(tester.getCenter(button).dx, closeTo(size.width / 2, 1));
          final previous = find.byTooltip('上一首').hitTestable();
          expect(like.dx, lessThan(tester.getCenter(previous).dx));
          for (final label in ['播放方式', '下载', '调节音量', '添加到歌单', '更多']) {
            final action = find.byTooltip(label).hitTestable();
            expect(tester.getCenter(action).dy, row);
          }
        }
      } else {
        final glass = find.ancestor(
          of: find.byKey(const ValueKey('player_playback_button')),
          matching: find.byType(AppGlass),
        );
        expect(tester.getRect(glass).overlaps(lyrics), isTrue);
        expect(
          tester.getRect(glass).contains(tester.getCenter(find.byType(Slider))),
          isTrue,
        );
        expect(play.dx, closeTo(320, 1));
        final previous = tester.getCenter(find.byTooltip('上一首'));
        final next = tester.getCenter(find.byTooltip('下一首'));
        expect(previous.dx, lessThan(play.dx));
        expect(play.dx - previous.dx, closeTo(next.dx - play.dx, 1));
        expect(previous.dy, play.dy);
        expect(next.dy, play.dy);
        final more = tester.getCenter(find.byTooltip('更多'));
        expect(more.dy, play.dy);
        expect(more.dx, greaterThan(next.dx));
        expect(
          tester
              .getBottomLeft(
                find.byKey(const ValueKey('player_playback_button')),
              )
              .dy,
          lessThanOrEqualTo(464),
        );
        await tester.tap(find.byTooltip('调节音量'));
        await tester.pumpAndSettle();
        final popup = tester.getRect(
          find.byKey(const ValueKey('volume_popup')),
        );
        expect(popup.height, greaterThan(popup.width));
        expect(popup.bottom, lessThan(play.dy));
        await tester.dragFrom(popup.center, const Offset(0, 40));
        await tester.pump();
        expect(music.player.volume, lessThan(.5));
        await tester.tapAt(const Offset(10, 10));
        tester.view.physicalSize = const Size(1200, 800);
        await tester.pumpAndSettle();
        final widePlay = tester.getCenter(
          find.byKey(const ValueKey('player_playback_button')),
        );
        expect(widePlay.dx, closeTo(600, 1));
        expect(
          tester.getCenter(find.byTooltip('更多')).dx - widePlay.dx,
          closeTo(tester.getRect(glass).right - 24 - 24 - widePlay.dx, 1),
        );
        expect(
          widePlay.dx - tester.getCenter(find.byTooltip('调节音量')).dx,
          lessThan(150),
        );
        await tester.tap(find.byTooltip('关闭播放页'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getTopLeft(page).dy, inExclusiveRange(0, 800));
        await tester.pumpAndSettle();
        expect(page, findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
