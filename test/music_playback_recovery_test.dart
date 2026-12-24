import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:rengar_music/core/local_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/music.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoCache extends AudioCache {
  @override
  Future<File> fileFor(List<Object?> identity) async =>
      throw const FileSystemException('Cache unavailable');
}

class _Player extends Fake implements AudioPlayer {
  final stops = <Completer<void>>[];
  AudioSource? loaded;
  int loads = 0;
  int plays = 0;
  bool failStop = false;
  bool failFirstLoad = true;
  bool hangLoad = false;
  final pendingLoad = Completer<Duration?>();
  @override
  Duration get position => Duration.zero;

  @override
  Future<void> stop() {
    if (failStop) throw StateError('Stop failed');
    final stop = Completer<void>();
    stops.add(stop);
    return stop.future;
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    loaded = audioSource;
    loads++;
    if (hangLoad) return pendingLoad.future;
    if (failFirstLoad && loads == 1) throw Exception('Source failed');
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> dispose() async {}
}

const _bad = Song(
  id: 'bad',
  title: 'Bad',
  artist: 'Artist',
  source: 'test',
  url: 'https://example.com/bad.mp3',
);
const _good = Song(
  id: 'good',
  title: 'Good',
  artist: 'Artist',
  source: 'test',
  url: 'https://example.com/good.mp3',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('本地歌曲直接加载应用内文件，不需要音源', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = _Player()
      ..failFirstLoad = false
      ..failStop = true;
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);
    final song = Song(
      id: "${'a' * 64}.mp3",
      title: '测试',
      artist: '本地歌曲',
      source: 'local',
    );
    final file = await importedFile(song.id);
    await file.create(recursive: true);
    await music.play(song, songs: [song]);
    expect((player.loaded as UriAudioSource).uri, file.uri);
    expect(player.plays, 1);
  });

  test('停止操作卡住时，失败后仍可播放其他歌曲', () async {
    final player = _Player();
    final music = MusicController(
      player: player,
      audioCache: _NoCache(),
      sourceStopTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(music.dispose);

    await music.play(_bad, songs: [_bad, _good]);
    expect(music.playbackError, isNotNull);
    await music.playQueueIndex(1);
    expect(music.current, _good);
    expect(music.resolvingSong, isNull);
    expect(music.playbackError, isNull);
    expect(player.loads, 2);
    expect(player.plays, 1);

    // A late completion of an earlier stop must not poison later operations.
    for (final stop in player.stops) {
      stop.complete();
    }
  });

  test('停止操作抛出异常时，仍可播放其他歌曲', () async {
    final player = _Player()..failStop = true;
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    await music.play(_bad, songs: [_bad, _good]);
    await music.playQueueIndex(1);
    expect(music.playbackError, isNull);
    expect(player.plays, 1);
  });

  test('播放器停止超时后重建播放器，后续歌曲不受旧操作阻塞', () async {
    final stalled = _Player();
    final replacement = _Player()..failFirstLoad = false;
    final music = MusicController(
      player: stalled,
      recoveryPlayerFactory: () => replacement,
      audioCache: _NoCache(),
      sourceStopTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(music.dispose);

    await music.play(_bad, songs: [_bad, _good]);
    expect(music.player, same(replacement));
    expect(music.playbackError, isNotNull);

    final next = music.playQueueIndex(1);
    await Future<void>.delayed(Duration.zero);
    for (final stop in replacement.stops) {
      stop.complete();
    }
    await next;
    expect(music.current, _good);
    expect(music.resolvingSong, isNull);
    expect(music.playbackError, isNull);
    expect(replacement.plays, 1);

    for (final stop in stalled.stops) {
      stop.complete();
    }
    expect(music.player, same(replacement));
  });

  test('加载超时后重建播放器并能播放下一首', () async {
    final stalled = _Player()
      ..hangLoad = true
      ..failStop = true;
    final replacement = _Player()
      ..failFirstLoad = false
      ..failStop = true;
    final music = MusicController(
      player: stalled,
      recoveryPlayerFactory: () => replacement,
      audioCache: _NoCache(),
      sourceLoadTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(music.dispose);

    await music.play(_bad, songs: [_bad, _good]);
    expect(music.player, same(replacement));
    await music.playQueueIndex(1);
    expect(music.current, _good);
    expect(music.playbackError, isNull);
    expect(replacement.plays, 1);
    stalled.pendingLoad.complete(null);
  });
}
