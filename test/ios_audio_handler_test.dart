import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/ios_audio_handler.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends AudioPlayer {
  bool isPlaying = false;
  Duration? sought;
  final changes = StreamController<PlayerState>.broadcast(sync: true);
  final sourceChanges = StreamController<SequenceState>.broadcast(sync: true);
  MediaItem? item;

  @override
  bool get playing => isPlaying;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Duration? get duration => const Duration(minutes: 3);
  @override
  Stream<PlayerState> get playerStateStream => changes.stream;
  @override
  Stream<SequenceState> get sequenceStateStream => sourceChanges.stream;
  @override
  SequenceState get sequenceState => SequenceState(
    sequence: item == null
        ? []
        : [AudioSource.uri(Uri.parse('https://example.com/song'), tag: item)],
    currentIndex: 0,
    shuffleIndices: const [0],
    shuffleModeEnabled: false,
    loopMode: LoopMode.off,
  );

  @override
  Future<void> seek(Duration? position, {int? index}) async =>
      sought = position;

  @override
  Future<void> dispose() async {
    await changes.close();
    await sourceChanges.close();
    await super.dispose();
  }
}

class _Controller extends MusicController {
  _Controller(this.fakePlayer) : super(player: fakePlayer);
  final _Player fakePlayer;
  int toggles = 0;
  int next = 0;
  int previous = 0;

  @override
  Future<void> togglePlayback() async {
    toggles++;
    fakePlayer.isPlaying = !fakePlayer.isPlaying;
    fakePlayer.changes.add(
      PlayerState(fakePlayer.isPlaying, ProcessingState.ready),
    );
  }

  @override
  Future<void> nextTrack({bool automatic = false}) async => next++;
  @override
  Future<void> previousTrack() async => previous++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'system controls operate the app queue and publish playback state',
    () async {
      final player = _Player();
      final controller = _Controller(player);
      final handler = IosAudioHandler()..attach(controller);

      expect(handler.playbackState.value.controls.map((c) => c.action), [
        MediaAction.skipToPrevious,
        MediaAction.play,
        MediaAction.skipToNext,
      ]);
      await handler.play();
      await handler.play();
      expect(controller.toggles, 1);
      expect(handler.playbackState.value.playing, isTrue);
      expect(handler.playbackState.value.controls[1].action, MediaAction.pause);
      await handler.pause();
      await handler.pause();
      expect(controller.toggles, 2);
      expect(handler.playbackState.value.playing, isFalse);

      await handler.skipToPrevious();
      await handler.skipToNext();
      await handler.seek(const Duration(seconds: 12));
      expect(controller.previous, 1);
      expect(controller.next, 1);
      expect(player.sought, const Duration(seconds: 12));

      player.item = const MediaItem(id: '1', title: '歌曲', artist: '歌手');
      player.sourceChanges.add(player.sequenceState);
      expect(handler.mediaItem.value?.title, '歌曲');
      expect(handler.mediaItem.value?.duration, const Duration(minutes: 3));

      handler.detach(controller);
      await handler.skipToNext();
      expect(controller.next, 1);
      expect(handler.mediaItem.value, isNull);
      controller.dispose();
    },
  );
}
