import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.idle;
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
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
  Future<void> dispose() async {}
}

void main() {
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
