import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/ios_audio_handler.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends Fake implements AudioPlayer {
  final events = StreamController<PlaybackEvent>.broadcast(sync: true);
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final sequences = StreamController<SequenceState>.broadcast(sync: true);
  final durations = StreamController<Duration?>.broadcast(sync: true);
  bool isPlaying = false;
  ProcessingState processing = ProcessingState.ready;
  Duration? seekPosition;

  @override
  Stream<PlaybackEvent> get playbackEventStream => events.stream;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<SequenceState> get sequenceStateStream => sequences.stream;
  @override
  Stream<Duration?> get durationStream => durations.stream;
  @override
  bool get playing => isPlaying;
  @override
  ProcessingState get processingState => processing;
  @override
  Duration get position => const Duration(seconds: 12);
  @override
  Duration get bufferedPosition => const Duration(seconds: 20);
  @override
  Duration? get duration => const Duration(minutes: 3);
  @override
  double get speed => 1;
  @override
  SequenceState get sequenceState => SequenceState(
    sequence: [
      AudioSource.uri(
        Uri.parse('https://example.com/song.mp3'),
        tag: const MediaItem(id: '1', title: 'Song', artist: 'Artist'),
      ),
    ],
    currentIndex: 0,
    shuffleIndices: [0],
    shuffleModeEnabled: false,
    loopMode: LoopMode.off,
  );

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seekPosition = position;
  }

  Future<void> close() async {
    await Future.wait([
      events.close(),
      states.close(),
      sequences.close(),
      durations.close(),
    ]);
  }
}

class _Controller extends Fake implements MusicController {
  _Controller(this.player);
  @override
  _Player player;
  int previous = 0;
  int next = 0;
  @override
  Song? resolvingSong;
  final listeners = <VoidCallback>[];

  @override
  void addListener(VoidCallback listener) => listeners.add(listener);
  @override
  void removeListener(VoidCallback listener) => listeners.remove(listener);
  void notify() {
    for (final listener in List<VoidCallback>.of(listeners)) {
      listener();
    }
  }

  @override
  Future<void> togglePlayback() async {
    player.isPlaying = !player.isPlaying;
    player.states.add(PlayerState(player.isPlaying, ProcessingState.ready));
  }

  @override
  Future<void> nextTrack({bool automatic = false}) async => next++;
  @override
  Future<void> previousTrack() async => previous++;
}

void main() {
  test('系统媒体信息和播放控制与应用播放器同步', () async {
    final player = _Player();
    final controller = _Controller(player);
    final handler = IosAudioHandler()..attach(controller);

    expect(handler.mediaItem.value?.title, 'Song');
    expect(handler.mediaItem.value?.duration, const Duration(minutes: 3));
    expect(handler.playbackState.value.controls, [
      MediaControl.skipToPrevious,
      MediaControl.play,
      MediaControl.skipToNext,
    ]);
    await handler.play();
    expect(handler.playbackState.value.playing, isTrue);
    expect(handler.playbackState.value.controls[1], MediaControl.pause);
    await handler.pause();
    await handler.skipToPrevious();
    await handler.skipToNext();
    await handler.seek(const Duration(seconds: 42));
    expect(player.playing, isFalse);
    expect(controller.previous, 1);
    expect(controller.next, 1);
    expect(player.seekPosition, const Duration(seconds: 42));

    handler.detach(controller);
    expect(handler.mediaItem.value, isNull);
    await player.close();
  });

  test('切歌临时停止播放器时保留系统媒体服务，解析结束后同步状态', () async {
    final player = _Player();
    final controller = _Controller(player);
    final handler = IosAudioHandler()..attach(controller);
    controller.resolvingSong = const Song(
      id: '2',
      title: 'Next',
      artist: 'Artist',
      source: 'test',
    );
    controller.notify();
    player.processing = ProcessingState.idle;
    player.events.add(PlaybackEvent());

    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.loading,
    );
    expect(
      handler.playbackState.value.controls,
      contains(MediaControl.skipToNext),
    );

    player.processing = ProcessingState.ready;
    player.isPlaying = true;
    player.events.add(PlaybackEvent(processingState: ProcessingState.ready));
    controller.resolvingSong = null;
    controller.notify();
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.ready,
    );
    expect(handler.playbackState.value.playing, isTrue);

    // A genuinely stopped or failed player still ends the media session.
    player.processing = ProcessingState.idle;
    player.isPlaying = false;
    player.events.add(PlaybackEvent());
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
    handler.detach(controller);
    expect(controller.listeners, isEmpty);
    await player.close();
  });

  test('播放器重建后系统控件订阅新播放器', () async {
    final oldPlayer = _Player();
    final newPlayer = _Player();
    final controller = _Controller(oldPlayer);
    final handler = IosAudioHandler()..attach(controller);
    controller.player = newPlayer;
    controller.notify();
    newPlayer.isPlaying = true;
    newPlayer.states.add(PlayerState(true, ProcessingState.ready));
    expect(handler.playbackState.value.playing, isTrue);
    await handler.seek(const Duration(seconds: 9));
    expect(newPlayer.seekPosition, const Duration(seconds: 9));
    handler.detach(controller);
    await oldPlayer.close();
    await newPlayer.close();
  });
}
