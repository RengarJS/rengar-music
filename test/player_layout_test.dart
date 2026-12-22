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
  double get volume => 1;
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

void main() {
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
    await tester.pump(const Duration(seconds: 4));
    expect(playerWindowControlsVisible.value, isFalse);
    newPlayer.states.add(PlayerState(false, ProcessingState.ready));
    await tester.pump();
    expect(playerWindowControlsVisible.value, isTrue);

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
  for (final type in [DeviceType.pad, DeviceType.pc]) {
    testWidgets('$type 播放页在小窗口中保持左右布局', (tester) async {
      tester.view.physicalSize = const Size(640, 480);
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
              body: MusicMiniPlayer(music: music, wideLayout: true),
            ),
          ),
        ),
      );
      await tester.tap(find.text('歌名'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wide_player_content')), findsOneWidget);
      final cover = tester.getRect(find.byKey(const ValueKey('player_cover')));
      final lyrics = tester.getRect(
        find.byKey(const ValueKey('player_lyrics_area')),
      );
      expect(cover.right, lessThan(lyrics.left));
      expect(tester.takeException(), isNull);
    });
  }
}
