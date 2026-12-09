import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'music.dart';

/// Shared system media controls on iOS and Android.
IosAudioHandler? iosAudioHandler;

/// Connects the system's Now Playing controls to the app's playback queue.
class IosAudioHandler extends BaseAudioHandler with SeekHandler {
  MusicController? _controller;
  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void attach(MusicController controller) {
    if (identical(_controller, controller)) return;
    if (_controller != null) detach(_controller!);
    _controller = controller;
    controller.addListener(_broadcastState);
    _bindPlayer(controller.player);
    _broadcastMediaItem();
    _broadcastState();
  }

  void _bindPlayer(AudioPlayer player) {
    if (identical(_player, player)) return;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _player = player;
    _subscriptions.addAll([
      player.playbackEventStream.listen((_) => _broadcastState()),
      player.playerStateStream.listen((_) => _broadcastState()),
      player.sequenceStateStream.listen((_) => _broadcastMediaItem()),
      player.durationStream.listen((_) => _broadcastMediaItem()),
    ]);
  }

  void detach(MusicController controller) {
    if (!identical(_controller, controller)) return;
    controller.removeListener(_broadcastState);
    _controller = null;
    _player = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    mediaItem.add(null);
    playbackState.add(PlaybackState());
  }

  void _broadcastMediaItem() {
    final player = _controller?.player;
    if (player == null) return;
    final tag = player.sequenceState.currentSource?.tag;
    mediaItem.add(
      tag is MediaItem ? tag.copyWith(duration: player.duration) : null,
    );
  }

  void _broadcastState() {
    final controller = _controller;
    if (controller == null) return;
    final player = controller.player;
    if (!identical(_player, player)) {
      _bindPlayer(player);
      _broadcastMediaItem();
    }
    // Switching tracks stops the old source while the next one is resolved.
    // Reporting idle here makes audio_service tear down iOS Now Playing.
    final processingState =
        player.processingState == ProcessingState.idle &&
            controller.resolvingSong != null
        ? AudioProcessingState.loading
        : const {
            ProcessingState.idle: AudioProcessingState.idle,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[player.processingState]!;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (player.playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        processingState: processingState,
        playing: player.playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
  }

  @override
  Future<void> play() async {
    final controller = _controller;
    if (controller != null && !controller.player.playing) {
      await controller.togglePlayback();
    }
  }

  @override
  Future<void> pause() async {
    final controller = _controller;
    if (controller != null && controller.player.playing) {
      await controller.togglePlayback();
    }
  }

  @override
  Future<void> skipToNext() async => _controller?.nextTrack();

  @override
  Future<void> skipToPrevious() async => _controller?.previousTrack();

  @override
  Future<void> seek(Duration position) async =>
      _controller?.player.seek(position);

  @override
  Future<void> stop() async => _controller?.player.stop();
}
