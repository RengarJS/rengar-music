import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';

class _Audio extends Fake implements AudioPlayer {
  @override
  Duration get duration => const Duration(minutes: 4);
  @override
  Duration get position => Duration.zero;
  @override
  Duration get bufferedPosition => Duration.zero;
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get bufferedPositionStream => const Stream.empty();
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => const Stream.empty();
  @override
  double get volume => .5;
  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.ready;
}

class _Music extends Fake implements MusicController {
  @override
  final player = _Audio();
  @override
  Song? resolvingSong;
  @override
  Song get current => const Song(
    id: '1',
    source: 'local',
    title: '一首有很长很长很长很长很长标题的歌曲',
    artist: 'Artist',
  );
  @override
  String? get currentSongQuality => null;
  @override
  String? get playbackError => null;
  @override
  bool get canSkipTracks => true;
  @override
  bool isFavorite(Song song) => false;
  @override
  PlaybackMode get playbackMode => PlaybackMode.sequential;
}

void main() {
  testWidgets('反复加载歌曲时保留播放按钮的语义节点', (tester) async {
    final music = _Music();
    final button = find.byKey(const ValueKey('player_playback_button'));
    int? nodeId;
    for (final loading in [false, true, false, true, false]) {
      music.resolvingSong = loading ? music.current : null;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: MusicMiniPlayer(music: music, wideLayout: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final node = tester.getSemantics(button);
      nodeId ??= node.id;
      expect(node.id, nodeId);
      expect(find.byTooltip(loading ? '加载中' : '播放'), findsOneWidget);
      expect(
        tester.widget<IconButton>(button).onPressed,
        loading ? isNull : isNotNull,
      );
    }
  });

  testWidgets('宽屏迷你播放器适配窗口宽度，手机保持紧凑布局', (tester) async {
    final music = _Music();
    for (final width in [900.0, 700.0, 560.0, 360.0]) {
      await tester.binding.setSurfaceSize(Size(width, 600));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: MusicMiniPlayer(music: music, wideLayout: true),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('上一首'), findsOneWidget);
      expect(find.text('04:00'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(width == 900 ? 2 : 1));
    }
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: music)),
        ),
      ),
    );
    expect(find.byType(Slider), findsNothing);
    expect(find.byTooltip('上一首'), findsNothing);
    await tester.binding.setSurfaceSize(null);
  });
}
