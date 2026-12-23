import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:amlv/amlv.dart' show LyricLine;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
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
  Duration? get duration => null;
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
  testWidgets('播放暂停向上切换，加载中断动画，完成后恢复播放键', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final player = _Player();
    final music = _Music(player)..current = _SwipeMusic.first;
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MusicMiniPlayer(music: music)),
      ),
    );
    final play = find.byIcon(Icons.play_arrow_rounded);
    final pause = find.byIcon(Icons.pause_rounded);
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
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => MusicMiniPlayer(music: music),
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
    await tester.pump(const Duration(seconds: 4));
    expect(playerWindowControlsVisible.value, isFalse);

    music.replacePlayer(newPlayer);
    await tester.pump();
    expect(playerWindowControlsVisible.value, isTrue);

    newPlayer.states.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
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
      tester.getCenter(inside(find.byIcon(Icons.pause_rounded))).dy,
      lessThan(y),
    );
    expect(
      tester.getCenter(inside(find.byIcon(Icons.play_arrow_rounded))).dy,
      greaterThan(y),
    );

    for (final state in [
      ProcessingState.idle,
      ProcessingState.loading,
      ProcessingState.buffering,
      ProcessingState.completed,
    ]) {
      newPlayer.states.add(PlayerState(true, ProcessingState.ready));
      await tester.pump(const Duration(seconds: 4));
      expect(playerWindowControlsVisible.value, isFalse);
      newPlayer.states.add(PlayerState(true, state));
      await tester.pump();
      expect(playerWindowControlsVisible.value, isTrue);
      if (state == ProcessingState.loading) {
        expect(inside(find.byType(CircularProgressIndicator)), findsOneWidget);
        expect(tester.widget<IconButton>(button).onPressed, isNull);
      }
      await tester.pump(const Duration(seconds: 4));
      expect(playerWindowControlsVisible.value, isTrue);
    }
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
      final music = MusicController(player: _Player())
        ..current = const Song(
          id: '1',
          title: '歌名',
          artist: '歌手',
          source: 'test',
        );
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
              body: MusicMiniPlayer(music: music, wideLayout: wide),
            ),
          ),
        ),
      );
      if (wide) expect(find.byTooltip('上一首'), findsOneWidget);
      if (wide) expect(find.byTooltip('下一首'), findsOneWidget);
      await tester.tap(find.text('歌名'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('wide_player_content')),
        wide ? findsOneWidget : findsNothing,
      );
      if (type != DeviceType.pc) {
        final button = find.byTooltip('调节音量');
        final rect = tester.getRect(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final popup = tester.getRect(
          find.byKey(const ValueKey('volume_popup')),
        );
        expect(popup.width, greaterThan(popup.height));
        expect(popup.overlaps(rect), isFalse);
        if (!wide) return;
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
        expect(play.dx, lessThan(lyrics.left));
        expect(play.dy, greaterThan(cover.bottom));
        expect(play.dy, lessThan(480));
      } else {
        expect(play.dy, greaterThan(lyrics.bottom));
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
      }
      expect(tester.takeException(), isNull);
    });
  }
}
