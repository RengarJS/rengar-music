import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_runtime.dart';

class _ChangedPlugin extends PluginRuntime {
  final attempts = <String?>[];
  final scripts = <String>[];

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    String? quality,
    bool silent = false,
    PluginCancellationToken? cancellationToken,
  }) async {
    scripts.add(script);
    attempts.add(identifiers['mediaMid']);
    return identifiers['mediaMid'] == 'new'
        ? {'ok': true, 'url': 'https://example.org/song.mp3'}
        : {
            'ok': false,
            'error': {'code': 'NOT_FOUND'},
          };
  }

  @override
  Future<Map<String, dynamic>> search({
    required String script,
    String? providerId,
    required String query,
    String type = 'song',
    String? cursor,
    bool silent = false,
    PluginCancellationToken? cancellationToken,
  }) async => {
    'items': [
      for (final mid in ['old', 'new'])
        {
          'provider': 'tx',
          'id': '1',
          'title': '歌',
          'artists': ['歌手'],
          'identifiers': {'mediaMid': mid},
        },
    ],
  };

  @override
  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    bool silent = false,
  }) async => {};
}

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
  @override
  Duration get position => Duration.zero;
  @override
  Future<void> stop() async => playing = false;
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

class _ReloadPlayer extends _Player {
  @override
  bool playing = false;
  int stops = 0;
  int loads = 0;

  @override
  Future<void> stop() async {
    stops++;
    playing = false;
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    if (playing) throw StateError('previous source is still playing');
    loads++;
    return Duration.zero;
  }

  @override
  Future<void> play() async => playing = true;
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
  TestWidgetsFlutterBinding.ensureInitialized();
  test('重新播放同一首歌时先停止旧音频源', () async {
    final player = _ReloadPlayer();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);
    const song = Song(
      id: '1',
      title: '歌',
      artist: '',
      source: 'test',
      url: 'https://example.org/song.mp3',
    );
    await music.play(song);
    expect(player.playing, isTrue);
    await music.play(song);
    expect(player.stops, 1);
    expect(player.loads, 2);
    expect(player.playing, isTrue);
    expect(music.resolvingSong, isNull);
    expect(music.playbackError, isNull);
  });

  test('切换音源后播放队列中的同一首歌，停止旧播放并使用新插件', () async {
    final root = await Directory.systemTemp.createTemp('switch-playing-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/plugins').create();
    for (final id in ['old', 'new']) {
      await File('${root.path}/plugins/$id.js').writeAsString(id);
    }
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const provider = PluginProvider(
      id: 'tx',
      name: 'QQ',
      capabilities: ['music.resolve'],
    );
    const oldSource = MusicSource(
      id: 'old',
      pluginId: 'old',
      name: 'old',
      version: '1',
      author: '',
      platforms: [provider],
    );
    const newSource = MusicSource(
      id: 'new',
      pluginId: 'new',
      name: 'new',
      version: '1',
      author: '',
      platforms: [provider],
    );
    final runtime = _ChangedPlugin();
    final player = _ReloadPlayer();
    final music = MusicController(
      player: player,
      runtime: runtime,
      audioCache: _NoCache(),
    )..sources = [oldSource, newSource];
    addTearDown(music.dispose);
    await music.enableSource(newSource, false);
    const song = Song(
      id: '1',
      title: '歌',
      artist: '歌手',
      source: 'tx',
      sourceId: 'old',
      identifiers: {
        'mediaMid': 'new',
        'songMid': 'mid-1',
        'token': 'private-token',
        'custom': 'private-custom-value',
      },
    );
    await music.play(song);
    await music.enableSource(newSource, true);
    await music.playQueueIndex(0);
    expect(runtime.scripts, ['old', 'new']);
    expect(player.stops, 1);
    expect(player.loads, 2);
    expect(player.playing, isTrue);
    expect(music.resolvingSong, isNull);
    expect(music.playbackError, isNull);
    final log = await DiagnosticLog.instance.read();
    expect(log, contains('播放插件: new; 版本: 1; 实例: new'));
    expect(log, contains('歌曲来源实例: old'));
    expect(log, contains('歌曲 ID: 1; 资源标识: [mediaMid=new, songMid=mid-1'));
    expect(log, contains('custom=sha256:'));
    expect(log, contains('请求音质: 默认'));
    expect(log, isNot(contains('https://example.org/song.mp3')));
    expect(log, isNot(contains('private-token')));
    expect(log, isNot(contains('private-custom-value')));
  });

  for (final rebound in [false, true]) {
    test(rebound ? '收藏重新绑定后仍能刷新旧插件的资源标识' : '队列切换插件后用新标识播放同平台同 ID 歌曲', () async {
      final root = await Directory.systemTemp.createTemp('switch-plugin-');
      addTearDown(() => root.delete(recursive: true));
      await Directory('${root.path}/plugins').create();
      await File('${root.path}/plugins/active.js').writeAsString('active');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(DiagnosticLog.instance.read);
      final runtime = _ChangedPlugin();
      final player = _LoadingPlayer()
        ..loaded.complete(Duration.zero)
        ..releaseGate.complete();
      final music =
          MusicController(
              player: player,
              runtime: runtime,
              audioCache: _NoCache(),
            )
            ..sources = const [
              MusicSource(
                id: 'active',
                pluginId: 'active',
                name: 'active',
                version: '1',
                author: '',
                platforms: [
                  PluginProvider(
                    id: 'tx',
                    name: 'QQ',
                    capabilities: [
                      'search',
                      'discover',
                      'playlist.list',
                      'playlist.detail',
                      'rank.detail',
                      'lyrics.get',
                      'music.resolve',
                    ],
                  ),
                ],
              ),
            ];
      addTearDown(music.dispose);
      final song = Song(
        id: '1',
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: rebound ? 'active' : 'old',
        sourcePluginId: 'old',
        identifiers: const {'mediaMid': 'old'},
      );
      if (rebound) {
        await music.play(song);
      } else {
        music.queue = [song];
        await music.playQueueIndex(0);
      }
      expect(runtime.attempts, ['old', 'new']);
      expect(player.playing, isTrue);
      expect(music.current!.identifiers['mediaMid'], 'new');
      expect(music.queue.single.sourceId, 'active');
    });
  }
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
