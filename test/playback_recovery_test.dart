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
  String firstSearchId = '1';
  bool onlyFresh = false;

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
      for (final mid in onlyFresh ? ['new'] : ['old', 'new'])
        {
          'provider': 'tx',
          'id': mid == 'old' ? firstSearchId : '1',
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

class _InputsPlugin extends PluginRuntime {
  final calls = <({String id, Map<String, String> identifiers})>[];
  final qualities = <String?>[];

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
    calls.add((id: id, identifiers: Map.of(identifiers)));
    qualities.add(quality);
    return {'ok': true, 'url': 'https://example.org/song.mp3'};
  }

  @override
  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    bool silent = false,
  }) async => {};
}

class _SearchPlugin extends _InputsPlugin {
  _SearchPlugin(this.items, {this.fail = false, this.failQuality});
  final List<Map<String, dynamic>> items;
  final bool fail;
  final String? failQuality;
  int searches = 0;
  final started = Completer<void>();
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    String? quality,
    bool silent = false,
    PluginCancellationToken? cancellationToken,
  }) {
    if (failQuality != null && quality == failQuality) {
      calls.add((id: id, identifiers: Map.of(identifiers)));
      qualities.add(quality);
      return Future.value({
        'ok': false,
        'error': {'code': 'NOT_FOUND'},
      });
    }
    return super.resolve(
      script: script,
      providerId: providerId,
      id: id,
      identifiers: identifiers,
      quality: quality,
      silent: silent,
      cancellationToken: cancellationToken,
    );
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
  }) async {
    searches++;
    if (!started.isCompleted) started.complete();
    if (gate != null) await gate!.future;
    if (fail) throw const FormatException('offline');
    return {'items': items};
  }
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
  Duration get position => Duration.zero;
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
  test('切换音源后回退音质时复用已匹配的标识并保留旧队列', () async {
    final root = await Directory.systemTemp.createTemp('match-quality-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/plugins').create();
    await File('${root.path}/plugins/new.js').writeAsString('new');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(DiagnosticLog.instance.read);
    final runtime = _SearchPlugin([
      {
        'provider': 'tx',
        'id': 'fresh',
        'title': '歌',
        'artists': ['歌手'],
        'qualities': ['320k', 'flac'],
      },
    ], failQuality: 'flac');
    final player = _ReloadPlayer();
    final music =
        MusicController(
            player: player,
            runtime: runtime,
            audioCache: _NoCache(),
          )
          ..sources = const [
            MusicSource(
              id: 'new',
              pluginId: 'new',
              name: 'new',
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
                  qualities: ['320k', 'flac'],
                  qualityNames: {'320k': '高品', 'flac': '无损'},
                ),
              ],
            ),
          ];
    addTearDown(music.dispose);
    await music.play(
      const Song(
        id: 'old',
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: 'old',
      ),
    );
    expect(runtime.searches, 1);
    expect(runtime.qualities, ['flac', '320k']);
    expect(runtime.calls.map((call) => call.id), ['fresh', 'fresh']);
    expect(music.queue.single.id, 'old');
    expect(player.playing, isTrue);
    expect(music.resolvingSong, isNull);

    final failedRuntime = _SearchPlugin([
      {
        'provider': 'tx',
        'id': 'fresh',
        'title': '歌',
        'artists': ['歌手'],
        'qualities': ['flac'],
      },
    ], failQuality: 'flac');
    final failedMusic = MusicController(
      player: _ReloadPlayer(),
      runtime: failedRuntime,
      audioCache: _NoCache(),
    )..sources = music.sources;
    addTearDown(failedMusic.dispose);
    await failedMusic.play(
      const Song(
        id: 'old',
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: 'old',
      ),
    );
    expect(failedRuntime.searches, 1);
    expect(failedRuntime.calls, hasLength(1));
    expect(failedMusic.queue.single.id, 'old');
    expect(failedMusic.playbackError, isNotNull);
  });

  test('匹配过程中切歌，旧搜索结果不能覆盖新播放', () async {
    final root = await Directory.systemTemp.createTemp('match-cancel-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/plugins').create();
    await File('${root.path}/plugins/new.js').writeAsString('new');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(DiagnosticLog.instance.read);
    final runtime = _SearchPlugin([
      {
        'provider': 'tx',
        'id': 'fresh',
        'title': '歌',
        'artists': ['歌手'],
      },
    ])..gate = Completer<void>();
    final player = _ReloadPlayer();
    final music =
        MusicController(
            player: player,
            runtime: runtime,
            audioCache: _NoCache(),
          )
          ..sources = const [
            MusicSource(
              id: 'new',
              pluginId: 'new',
              name: 'new',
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
    final previous = music.play(
      const Song(
        id: 'old',
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: 'old',
      ),
    );
    await runtime.started.future;
    const next = Song(
      id: 'direct',
      title: '新歌',
      artist: '',
      source: 'test',
      url: 'https://example.org/direct.mp3',
    );
    await music.play(next);
    runtime.gate!.complete();
    await previous;
    expect(music.current?.id, 'direct');
    expect(music.queue.single.id, 'direct');
    expect(music.resolvingSong, isNull);
    expect(runtime.calls, isEmpty);
    expect(player.playing, isTrue);
  });

  test('切换音源先搜索歌曲，匹配不唯一或搜索失败时停止解析', () async {
    final root = await Directory.systemTemp.createTemp('match-source-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/plugins').create();
    await File('${root.path}/plugins/new.js').writeAsString('new');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(DiagnosticLog.instance.read);
    const source = MusicSource(
      id: 'new',
      pluginId: 'new-plugin',
      name: 'new',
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
    );
    Map<String, dynamic> result(String id) => {
      'provider': 'tx',
      'id': id,
      'title': '歌',
      'artists': ['歌手'],
      'identifiers': {'songMid': id},
    };
    for (final (items, fail, expectedError) in [
      ([result('fresh')], false, null),
      (<Map<String, dynamic>>[], false, '当前音源未找到匹配的歌曲'),
      ([result('one'), result('two')], false, '当前音源找到多个同名歌曲，请重新搜索选择'),
      ([result('old-opaque-id'), result('two')], false, '当前音源找到多个同名歌曲，请重新搜索选择'),
      (
        [
          {...result('different'), 'durationMs': 300000},
        ],
        false,
        '当前音源未找到匹配的歌曲',
      ),
      (<Map<String, dynamic>>[], true, '搜索匹配歌曲失败，请检查音源或网络后重试'),
    ]) {
      final runtime = _SearchPlugin(items, fail: fail);
      final player = _ReloadPlayer();
      final music = MusicController(
        player: player,
        runtime: runtime,
        audioCache: _NoCache(),
      )..sources = [source];
      addTearDown(music.dispose);
      const song = Song(
        id: 'old-opaque-id',
        title: '歌',
        artist: '歌手',
        duration: Duration(minutes: 3),
        source: 'tx',
        sourceId: 'old',
        sourcePluginId: 'old-plugin',
      );
      await music.play(song);
      expect(runtime.searches, 1);
      expect(music.resolvingSong, isNull);
      if (expectedError == null) {
        expect(runtime.calls.single.id, 'fresh');
        expect(runtime.calls.single.identifiers, {'songMid': 'fresh'});
        expect(music.queue.single.id, song.id);
        expect(music.queue.single.sourceId, 'old');
        expect(music.current?.id, song.id);
        expect(player.playing, isTrue);
      } else {
        expect(runtime.calls, isEmpty);
        expect(music.playbackError, expectedError);
        expect(music.queue.single.id, song.id);
      }
    }
    final unknownRuntime = _SearchPlugin([result('fresh')]);
    final unknownMusic = MusicController(
      player: _ReloadPlayer(),
      runtime: unknownRuntime,
      audioCache: _NoCache(),
    )..sources = [source];
    addTearDown(unknownMusic.dispose);
    await unknownMusic.play(
      const Song(id: 'unknown-id', title: '歌', artist: '歌手', source: 'tx'),
    );
    expect(unknownRuntime.searches, 1);
    expect(unknownRuntime.calls.single.id, 'fresh');
    expect(unknownMusic.queue.single.id, 'unknown-id');

    final runtime = _SearchPlugin([]);
    final music =
        MusicController(
            player: _ReloadPlayer(),
            runtime: runtime,
            audioCache: _NoCache(),
          )
          ..sources = const [
            MusicSource(
              id: 'new',
              pluginId: 'new-plugin',
              name: 'new',
              version: '1',
              author: '',
              platforms: [
                PluginProvider(
                  id: 'tx',
                  name: 'QQ',
                  capabilities: ['music.resolve'],
                ),
              ],
            ),
          ];
    addTearDown(music.dispose);
    await music.play(
      const Song(
        id: 'old-opaque-id',
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: 'old',
        sourcePluginId: 'old-plugin',
      ),
    );
    expect(runtime.searches, 0);
    expect(runtime.calls, isEmpty);
    expect(music.playbackError, '当前音源暂时无法搜索匹配歌曲');
  });

  test('洛雪播放旧 QQ 数组 ID 时拆出主标识，其他格式保持原样', () async {
    final root = await Directory.systemTemp.createTemp('legacy-song-id-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/plugins').create();
    await File('${root.path}/plugins/active.js').writeAsString('active');
    await File('${root.path}/plugins/adapter.js').writeAsString('adapter');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(DiagnosticLog.instance.read);
    const provider = PluginProvider(
      id: 'tx',
      name: 'QQ',
      capabilities: ['music.resolve'],
    );
    const adapter = MusicSource(
      id: 'adapter',
      pluginId: 'rengar.lx.adapter',
      name: 'adapter',
      version: '1',
      author: '',
      isAdapter: true,
      platforms: [],
    );
    const legacy =
        '["002JWeJK03Zzow",{"songmid":"002JWeJK03Zzow","songId":"647956"}]';
    const malformed =
        '["002JWeJK03Zzow",{"songmid":"DIFFERENT","songId":"647956"}]';
    for (final (id, useAdapter, expectedId, expectedIdentifiers) in [
      (
        legacy,
        true,
        '002JWeJK03Zzow',
        {'songmid': '002JWeJK03Zzow', 'songId': '647956'},
      ),
      (malformed, true, malformed, <String, String>{}),
      (legacy, false, legacy, <String, String>{}),
      ('plain-id', true, 'plain-id', <String, String>{}),
    ]) {
      final runtime = _InputsPlugin();
      final player = _ReloadPlayer();
      final source = MusicSource(
        id: 'active',
        pluginId: 'active',
        name: 'active',
        version: '1',
        author: '',
        adapterId: useAdapter ? 'rengar.lx.adapter' : null,
        platforms: const [provider],
      );
      final music = MusicController(
        player: player,
        runtime: runtime,
        audioCache: _NoCache(),
      )..sources = [source, adapter];
      addTearDown(music.dispose);
      final song = Song(
        id: id,
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: 'active',
      );
      await music.play(song);
      expect(runtime.calls, hasLength(1));
      expect(runtime.calls.single.id, expectedId);
      expect(runtime.calls.single.identifiers, expectedIdentifiers);
      expect(player.playing, isTrue);
      expect(music.resolvingSong, isNull);
      expect(music.queue.single.id, id);
    }
    final log = await DiagnosticLog.instance.read();
    expect(log, contains('解析使用的 ID: 002JWeJK03Zzow'));
  });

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
    addTearDown(DiagnosticLog.instance.read);
    const provider = PluginProvider(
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
    final runtime = _ChangedPlugin()..onlyFresh = true;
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
      final runtime = _ChangedPlugin()..onlyFresh = true;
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
        id: rebound ? '1' : '["1",{"songmid":"1","songId":"42"}]',
        title: '歌',
        artist: '歌手',
        source: 'tx',
        sourceId: rebound ? 'active' : 'old',
        sourcePluginId: 'old',
        identifiers: const {'mediaMid': 'old'},
      );
      runtime.firstSearchId = song.id;
      if (rebound) {
        await music.play(song);
      } else {
        music.queue = [song];
        await music.playQueueIndex(0);
      }
      expect(runtime.attempts, ['new']);
      expect(player.playing, isTrue);
      expect(music.current!.identifiers['mediaMid'], 'old');
      expect(music.queue.single.sourceId, song.sourceId);
      if (!rebound) {
        final log = await DiagnosticLog.instance.read();
        expect(
          log,
          contains(
            '歌曲 ID: ["1",{"songmid":"1","songId":"42"}]; 资源标识: [mediaMid=new]',
          ),
        );
        expect(log, contains('解析使用的 ID: 1'));
      }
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
