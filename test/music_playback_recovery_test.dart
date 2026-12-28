import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:rengar_music/core/local_audio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MetadataRuntime extends PluginRuntime {
  int requests = 0;
  String? lastQuery;
  final searched = <String?>[];
  @override
  Future<Map<String, dynamic>> search({
    PluginCancellationToken? cancellationToken,
    required String script,
    String? providerId,
    required String query,
    String type = 'song',
    String? cursor,
    bool silent = false,
  }) async {
    expect(silent, isTrue);
    lastQuery = query;
    searched.add(providerId);
    if (providerId == 'wy') return {'items': []};
    final (title, artist) = switch (query) {
      '难念的经 周华健' => ('难念的经', '周华健'),
      '六哲 被伤过的心还可以爱谁' => ('被伤过的心还可以爱谁', '六哲'),
      _ => ('示例', '甲'),
    };
    return {
      'items': [
        {
          'provider': 'test',
          'id': '1',
          'title': title,
          'artists': [artist],
          'cover': 'https://example.org/1.jpg',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    bool silent = false,
  }) async {
    expect(silent, isTrue);
    expect(id, '1');
    requests++;
    return {
      'lines': [
        {'startTimeMs': 0, 'text': '测试行'},
      ],
    };
  }
}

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

  test('本地歌曲按文件名匹配插件封面和歌词，未匹配时跳过', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await File('${dir.path}/plugins/test.js').create(recursive: true);
    final runtime = _MetadataRuntime();
    final music = MusicController(player: _Player(), runtime: runtime);
    addTearDown(music.dispose);
    music.sources = const [
      MusicSource(
        id: 'test',
        name: 'test',
        version: '1',
        author: 'test',
        pluginId: 'test',
        qualities: ['atmos'],
        platforms: [
          PluginProvider(id: 'tx', name: 'QQ音乐', capabilities: []),
          PluginProvider(
            id: 'test',
            name: 'test',
            capabilities: ['search', 'lyrics.get'],
          ),
          PluginProvider(id: 'wy', name: '网易云', capabilities: ['search']),
        ],
      ),
    ];
    const song = Song(
      id: 'local.mp3',
      title: '甲 - 示例',
      artist: '本地歌曲',
      source: 'local',
    );
    await music.addLocalAudio([song]);
    music.current = song;
    music.queue = [song];
    music.queueIndex = 0;
    await music.loadLyrics();
    expect(music.current!.playbackTitle, '示例');
    expect(music.current!.playbackArtist, '甲');
    expect(music.queue.single.playbackTitle, '示例');
    expect(music.localPlaylists.last.songs.single.title, song.title);
    expect(music.localPlaylists.last.songs.single.artist, song.artist);
    expect(music.current!.id, song.id);
    expect(music.current!.cover, 'https://example.org/1.jpg');
    expect(music.localPlaylists.last.songs.single.cover, music.current!.cover);
    expect(music.lyrics.single.content, '测试行');
    music.current = const Song(
      id: 'other.mp3',
      title: '乙 - 示例',
      artist: '本地歌曲',
      source: 'local',
    );
    await music.loadLyrics();
    expect(music.current!.cover, isNull);
    expect(music.lyrics, isEmpty);
    expect(runtime.requests, 1);
    for (final (filename, query) in [
      ('01. 甲 - 示例', '甲 示例'),
      ('难念的经-周华健-wy', '难念的经 周华健'),
      ('六哲 - 被伤过的心还可以爱谁 - tx - ATMOS', '六哲 被伤过的心还可以爱谁'),
    ]) {
      music.current = Song(
        id: '$filename.mp3',
        title: filename,
        artist: '本地歌曲',
        source: 'local',
      );
      await music.loadLyrics(forceRefresh: true);
      expect(runtime.lastQuery, query);
      expect(music.current!.title, filename);
      expect(music.current!.playbackTitle, isNot(filename));
      expect(music.current!.playbackArtist, isNot('本地歌曲'));
      expect(music.current!.cover, 'https://example.org/1.jpg');
      expect(music.lyrics.single.content, '测试行');
    }
    expect(runtime.requests, 4);
    expect(runtime.searched, ['test', 'test', 'test', 'wy', 'test', 'test']);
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
