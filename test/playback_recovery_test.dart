import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _NoCache extends Fake implements AudioCache {
  @override
  Future<Never> fileFor(List<Object?> identity) async =>
      throw StateError('offline');
  @override
  void retainPlaybackSource(AudioSource? current) {}
  @override
  void dispose() {}
}

class _LoadingPlayer extends _Player {
  final opened = Completer<void>();
  final loaded = Completer<Duration?>();
  final releaseGate = Completer<void>();
  int disposeCalls = 0;
  @override
  bool playing = false;
  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) {
    opened.complete();
    return loaded.future;
  }

  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> dispose() {
    disposeCalls++;
    return releaseGate.future;
  }
}

class _Music extends MusicController {
  _Music() : super(player: _Player());
  int attempts = 0;

  @override
  Future<void> retryQueueLoading() async {
    if (++attempts == 1) {
      queueLoadError = 'offline';
      return;
    }
    queueLoadError = null;
    queueCursor = null;
    queue.add(Song(id: '2', title: '2', artist: '', source: 'test'));
  }

  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {
    queueIndex = index;
  }
}

void main() {
  test('加载时连续下一首、上一首，旧加载不阻塞或覆盖最新播放', () async {
    final players = List.generate(3, (_) => _LoadingPlayer());
    players.last.releaseGate.complete();
    var index = 0;
    final music =
        MusicController(
            player: players.first,
            recoveryPlayerFactory: () => players[++index],
            audioCache: _NoCache(),
          )
          ..queue = List.generate(
            2,
            (i) => Song(
              id: '$i',
              title: '$i',
              artist: '',
              source: 'qq',
              url: 'https://example.org/$i.mp3',
            ),
          );
    addTearDown(music.dispose);
    final first = music.playQueueIndex(0);
    await players.first.opened.future;
    final next = music.nextTrack();
    await players[1].opened.future;
    expect(players.first.disposeCalls, 1);
    expect(music.queueIndex, 1);
    final previous = music.previousTrack();
    await players.last.opened.future;
    expect(players[1].disposeCalls, 1);
    players.last.loaded.complete(Duration.zero);
    await previous;
    expect(players.last.playing, isTrue);
    players[1].loaded.completeError(StateError('cancelled'));
    players.first.loaded.complete(Duration.zero);
    await Future.wait([first, next]);
    expect(music.queueIndex, 0);
    expect(music.resolvingSong, isNull);
    for (final old in players.take(2)) {
      old.releaseGate.complete();
      expect(old.disposeCalls, 1);
      expect(old.playing, isFalse);
    }
  }, timeout: const Timeout(Duration(seconds: 5)));

  test('分页断网后自动切歌不循环重试，手动下一曲可再次加载', () async {
    final music = _Music()
      ..queue = [Song(id: '1', title: '1', artist: '', source: 'test')]
      ..queueIndex = 0
      ..queueCursor = 'next';
    addTearDown(music.dispose);
    await music.nextTrack();
    await music.nextTrack(automatic: true);
    expect(music.attempts, 1);
    await music.nextTrack();
    expect(music.queueIndex, 1);
  });
}
