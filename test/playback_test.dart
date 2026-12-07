// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const plugin = '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"Test","provides":{"providers":[{"id":"test","name":"Test","protocols":["music.search@1","music.resolve@1"]}]}};
exports.activate = async ctx => {
  ctx.providers.register('test', {tracks:{
    search: async () => ({items:[]}),
    resolve: async (ref, quality, operation) => {
      if (!operation.signal || ref.data.token !== 'original' || quality !== undefined) throw new Error('bad arguments');
      if (ref.id === 'bad') return ctx.playback.failure({code:'NOT_FOUND', message:'secret'});
      if (ref.id === 'http') return {ok:true, url:'http://example.com/song.mp3', requestHeaders:{'Referer':'https://example.com/'}};
      if (ref.id === 'invalid') return {ok:true, url:'file:///tmp/song.mp3'};
      return {ok:true, url:'https://example.com/' + ref.id + '.mp3', requestHeaders:{'X-Test':'value'}};
    }
  }});
};
''';

class UnavailableAudioCache extends AudioCache {
  @override
  Future<File> fileFor(List<Object?> identity) =>
      Future.error(StateError('Cache unavailable in widget tests'));
}

// Keep the resolved URL visible to the fake player on Darwin, where the real
// cache normally replaces it with an isolated loopback proxy URL.
class QualityTestAudioCache extends AudioCache {
  QualityTestAudioCache({super.directory});

  @override
  Future<UriAudioSource> isolatedSource({
    required File file,
    required Uri uri,
    Map<String, String>? headers,
    Object? tag,
    bool preferPreciseTiming = false,
  }) async => AudioSource.uri(uri, headers: headers, tag: tag);
}

class FakePlayer extends AudioPlayer {
  final states = StreamController<ProcessingState>.broadcast();
  final errors = StreamController<PlayerException>.broadcast();
  final playbackPositions = StreamController<Duration>.broadcast();
  final loaded = <UriAudioSource>[];
  bool isPlaying = false;
  ProcessingState state = ProcessingState.ready;
  int seekCount = 0;
  Duration? lastInitialPosition;

  @override
  Stream<ProcessingState> get processingStateStream => states.stream;
  @override
  Stream<PlayerException> get errorStream => errors.stream;
  @override
  Stream<Duration> get positionStream => playbackPositions.stream;
  @override
  ProcessingState get processingState => state;
  @override
  bool get playing => isPlaying;
  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    loaded.add(
      audioSource is LockCachingAudioSource
          ? AudioSource.uri(
              audioSource.uri,
              headers: audioSource.headers,
              tag: audioSource.tag,
            )
          : audioSource as UriAudioSource,
    );
    lastInitialPosition = initialPosition;
    return const Duration(seconds: 60);
  }

  @override
  Future<void> play() async {
    isPlaying = true;
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
  }

  @override
  Future<void> stop() async {
    isPlaying = false;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seekCount++;
  }

  @override
  Future<void> dispose() async {
    await states.close();
    await errors.close();
    await playbackPositions.close();
    await super.dispose();
  }
}

class QualityRuntime extends CeruRuntime {
  final qualities = <String?>[];

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    qualities.add(quality);
    return {'ok': true, 'url': 'https://example.com/song.mp3'};
  }
}

class PlatformFallbackRuntime extends CeruRuntime {
  final attempts = <String>[];
  final searches = <String>[];
  bool allFail = false;

  @override
  Future<Map<String, dynamic>> searchPage({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) async {
    searches.add(providerId);
    return {
      'items': [
        {
          'ref': {'id': providerId, 'providerId': providerId},
          'title': '歌曲',
          'metadata': {
            'artists': ['歌手'],
          },
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    attempts.add('$providerId:$quality');
    if (allFail || providerId != 'c' || quality != '128k') return {'ok': false};
    return {'ok': true, 'url': 'https://example.com/song.mp3'};
  }
}

class SwitchingRuntime extends CeruRuntime {
  final qualities = <String?>[];
  final failResolve = <String>{};

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    qualities.add(quality);
    if (failResolve.contains(quality)) {
      return {
        'ok': false,
        'error': {'code': 'UNSUPPORTED'},
      };
    }
    return {
      'ok': true,
      'url': 'https://example.com/${resource['id']}.mp3?quality=$quality',
    };
  }
}

class SwitchingPlayer extends FakePlayer {
  final failLoad = <String>{};
  final failPlay = <String>{};
  Duration currentPosition = Duration.zero;

  @override
  Duration get position => currentPosition;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    final uri = audioSource is LockCachingAudioSource
        ? audioSource.uri
        : (audioSource as UriAudioSource).uri;
    final quality = uri.queryParameters['quality'];
    if (failLoad.contains(quality)) throw Exception('load failed');
    return super.setAudioSource(
      audioSource,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<void> play() async {
    if (loaded.isNotEmpty &&
        failPlay.contains(loaded.last.uri.queryParameters['quality'])) {
      throw Exception('play failed');
    }
    await super.play();
  }
}

class RetryingQualityRuntime extends CeruRuntime {
  final qualities = <String?>[];

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    qualities.add(quality);
    return {
      'ok': true,
      'url':
          'https://example.com/audio?quality=$quality&attempt=${qualities.length}',
    };
  }
}

class RetryingQualityPlayer extends SwitchingPlayer {
  final flacUrls = <Uri>[];
  bool hangFlac = false;
  int stopCount = 0;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) {
    final uri = audioSource is LockCachingAudioSource
        ? audioSource.uri
        : (audioSource as UriAudioSource).uri;
    if (uri.queryParameters['quality'] == 'flac') {
      flacUrls.add(uri);
      if (hangFlac) return Completer<Duration?>().future;
    }
    return super.setAudioSource(
      audioSource,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<void> stop() async {
    stopCount++;
    await super.stop();
  }
}

class SlowFallbackRuntime extends CeruRuntime {
  final pending = Completer<Map<String, dynamic>>();
  final requests = <(String, String?)>[];
  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    final id = resource['id'] as String;
    requests.add((id, quality));
    if (id == '1' && quality == '320k') return {'ok': false};
    if (id == '1' && quality == '128k') return pending.future;
    return {'ok': true, 'url': 'https://example.com/$id.mp3'};
  }
}

class PendingQualityRuntime extends CeruRuntime {
  final requests = <(String?, Completer<Map<String, dynamic>>)>[];

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) {
    final result = Completer<Map<String, dynamic>>();
    requests.add((quality, result));
    return result.future;
  }
}

class DelayedRuntime extends CeruRuntime {
  final requests = <String, Completer<Map<String, dynamic>>>{};
  final tokens = <String, CeruCancellationToken?>{};

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) {
    final id = resource['id'] as String;
    tokens[id] = cancellationToken;
    return requests.putIfAbsent(id, Completer.new).future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('普通操作中跳过插件启动时的重复更新检查', () async {
    const script = """
exports.manifest = {id:'test', version:'1', config:{}};
exports.activate = async ctx => {
  const response = await ctx.http.create({baseURL:'https://example.com/'}).request('script');
  ctx.providers.register('test', {tracks:{
    search: async () => ({items: [{id: response.data.update ? 'unexpected' : 'ok'}]})
  }});
};
""";
    const runtime = CeruRuntime(
      testResponse: {
        'status': 200,
        'headers': {},
        'body': '{"update":{"version":"2"}}',
      },
    );
    final items = await runtime.search(
      script: script,
      providerId: 'test',
      query: '',
    );
    expect(items.single['id'], 'ok');
  });

  test('显式检查更新时等待插件的异步检查并接收更新信息', () async {
    const script = """
exports.manifest = {id:'test', version:'1', config:{}};
exports.activate = async ctx => {
  void (async () => {
    const response = await ctx.http.create({baseURL:'https://example.com/'}).request('script');
    if (response.data.update) await ctx.ui.pluginUpdate.request(response.data.update);
  })();
};
""";
    const runtime = CeruRuntime(
      testResponse: {
        'status': 200,
        'headers': {},
        'body': '{"update":{"version":"2","url":"https://example.com/new.js"}}',
      },
    );
    final result = await runtime.checkUpdate(script: script);
    expect(result['requested'], isTrue);
    expect(result['failed'], isFalse);
    expect(result['update'], {
      'version': '2',
      'url': 'https://example.com/new.js',
    });
  });

  test('解析传递完整资源引用，并返回请求头及标准错误', () async {
    const runtime = CeruRuntime();
    final resource = {
      'id': '42',
      'providerId': 'test',
      'kind': 'track',
      'data': {'token': 'original'},
    };
    final result = await runtime.resolve(
      script: plugin,
      providerId: 'test',
      resource: resource,
    );
    expect(result['url'], 'https://example.com/42.mp3');
    expect(result['requestHeaders'], {'X-Test': 'value'});
    final failure = await runtime.resolve(
      script: plugin,
      providerId: 'test',
      resource: {...resource, 'id': 'bad'},
    );
    expect(failure['ok'], false);
    expect(failure['error']['code'], 'NOT_FOUND');
  });

  test('取消运行中的音源解析会结束等待', () async {
    const slowPlugin = '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"Test","provides":{"providers":[{"id":"test","name":"Test","protocols":["music.resolve@1"]}]}};
exports.activate = async ctx => ctx.providers.register('test', {tracks:{resolve: async () => new Promise(() => {})}});
''';
    final token = CeruCancellationToken();
    final pending = const CeruRuntime().resolve(
      script: slowPlugin,
      providerId: 'test',
      resource: {'id': '1'},
      cancellationToken: token,
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    token.cancel();
    await expectLater(pending, throwsA(isA<CeruOperationCancelled>()));
  });

  test('命中歌曲缓存时跳过音源地址请求，清空后重新解析', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-cached-play-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(plugin);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final cache = AudioCache(directory: () async => dir);
    final file = await cache.fileFor(['fixture', 'test', '1', null]);
    await file.writeAsString('cached audio');
    final runtime = QualityRuntime();
    final controller = MusicController(
      player: FakePlayer(),
      runtime: runtime,
      audioCache: cache,
    );
    await controller.initialize();
    controller.sources = [
      const MusicSource(id: 'fixture', name: 'Test', version: '', author: ''),
    ];
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '歌曲',
    }, sourceId: 'fixture');
    await controller.play(song);
    expect(runtime.qualities, isEmpty);
    expect(controller.playbackError, isNull);
    await cache.clear();
    await controller.play(song);
    expect(runtime.qualities, [null]);
    controller.dispose();
  });

  test('各平台音质依次失败后换平台，全部失败后停止', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp(
      'rengar-platform-fallback-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    const protocols = ['music.search@1', 'music.resolve@1'];
    final providers = [
      for (final id in ['a', 'b', 'c'])
        CeruProvider(
          id: id,
          name: id,
          protocols: protocols,
          qualities: const ['128k', '320k'],
        ),
    ];
    final manifest = {
      'manifestVersion': 3,
      'engines': {'logicRuntime': 'ceru-js@1'},
      'id': 'test.plugin',
      'name': 'Test',
      'provides': {
        'providers': [
          for (final p in providers)
            {
              'id': p.id,
              'name': p.name,
              'protocols': p.protocols,
              'qualities': p.qualities,
            },
        ],
      },
    };
    await File('${sourceDir.path}/fixture.js').writeAsString(
      'exports.manifest = ${jsonEncode(manifest)}; exports.activate = () => {};',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = PlatformFallbackRuntime();
    final controller = MusicController(
      player: FakePlayer(),
      runtime: runtime,
      audioCache: UnavailableAudioCache(),
    );
    await controller.initialize();
    controller.sources = [
      MusicSource(
        id: 'fixture',
        name: 'Test',
        version: '',
        author: '',
        platforms: providers,
      ),
    ];
    final song = Song.fromCeru({
      'ref': {'id': 'a', 'providerId': 'a'},
      'title': '歌曲',
      'metadata': {
        'artists': ['歌手'],
      },
    }, sourceId: 'fixture');
    await controller.play(song);
    expect(runtime.attempts, [
      'a:320k',
      'a:128k',
      'b:320k',
      'b:128k',
      'c:320k',
      'c:128k',
    ]);
    expect(controller.current?.source, 'c');
    expect(controller.playbackError, isNull);
    runtime.attempts.clear();
    runtime.searches.clear();
    runtime.allFail = true;
    await controller.selectPlatformQuality(
      controller.sources.single,
      providers.last,
      '320k',
    );
    await controller.play(song);
    expect(runtime.attempts, [
      'a:320k',
      'a:128k',
      'b:320k',
      'b:128k',
      'c:320k',
      'c:128k',
    ]);
    expect(runtime.searches, ['b', 'c']);
    expect(controller.playbackError, isNotNull);
    controller.dispose();
  });

  test('播放时传递平台音质，失效设置回退到平台第二个音质', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-quality-play-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = QualityRuntime();
    final controller = MusicController(player: FakePlayer(), runtime: runtime);
    final switches = <({String unavailable, String selected, String source})>[];
    final switchSubscription = controller.qualitySwitches.listen(switches.add);
    addTearDown(switchSubscription.cancel);
    await controller.initialize();
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      qualities: ['128k', 'flac', 'hires'],
      platforms: [
        CeruProvider(
          id: 'test',
          name: 'Test',
          protocols: ['music.resolve@1'],
          qualities: ['128k', 'flac', 'hires'],
        ),
      ],
    );
    controller.sources = [source];
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '歌曲',
    }, sourceId: 'fixture');
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      'flac',
    );
    await controller.play(song);
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      'hires',
    );
    await controller.play(song);
    expect(runtime.qualities, ['flac', 'flac']);
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      'flac',
    );
    final limitedSong = Song.fromCeru({
      'ref': {'id': '2', 'providerId': 'test'},
      'title': '歌曲',
      'metadata': {
        'qualities': ['128k'],
      },
    }, sourceId: 'fixture');
    await controller.play(limitedSong);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(switches, [(unavailable: 'flac', selected: '128k', source: 'test')]);
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      '128k',
    );
    controller.dispose();
  });

  test('自动和手动切换同步平台音质并保留进度和暂停状态', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-fallback-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["hires","flac","320k","128k"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = SwitchingRuntime()..failResolve.addAll(['320k', '128k']);
    final player = SwitchingPlayer()..failLoad.add('flac');
    final controller = MusicController(
      player: player,
      runtime: runtime,
      audioCache: QualityTestAudioCache(directory: () async => dir),
    );
    final switches = <({String unavailable, String selected, String source})>[];
    final switchSubscription = controller.qualitySwitches.listen(switches.add);
    addTearDown(switchSubscription.cancel);
    await controller.initialize();
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      qualities: ['128k', '320k', 'flac', 'hires'],
      platforms: [
        CeruProvider(
          id: 'test',
          name: 'Test',
          protocols: ['music.resolve@1'],
          qualities: ['128k', '320k', 'flac', 'hires'],
        ),
      ],
    );
    controller.sources = [source];
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      '320k',
    );
    Song makeSong(String id) => Song.fromCeru({
      'ref': {'id': id, 'providerId': 'test'},
      'title': id,
      'metadata': {
        'qualities': ['hires', 'flac', '320k', '128k'],
      },
    }, sourceId: 'fixture');
    final first = makeSong('1');
    final second = makeSong('2');
    await controller.play(first, songs: [first, second]);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(switches, [
      (unavailable: '320k', selected: 'hires', source: 'test'),
    ]);
    expect(runtime.qualities, ['320k', '128k', 'flac', 'hires']);
    expect(controller.currentSongQuality, 'hires');
    expect(controller.currentSongQualities, ['128k', '320k', 'flac', 'hires']);
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      'hires',
    );
    expect((await controller.storage.readPlatformQualities())?['fixture'], {
      'test': 'hires',
    });
    expect(controller.playbackError, isNull);
    player.currentPosition = const Duration(seconds: 42);
    await controller.togglePlayback();
    runtime.failResolve.clear();
    await controller.selectSongQuality('128k');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(switches, hasLength(1));
    expect(controller.currentSongQuality, '128k');
    expect(player.lastInitialPosition, const Duration(seconds: 42));
    expect(player.playing, isFalse);
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      '128k',
    );
    expect((await controller.storage.readPlatformQualities())?['fixture'], {
      'test': '128k',
    });
    await controller.nextTrack();
    expect(runtime.qualities.last, '128k');
    expect(controller.currentSongQuality, '128k');
    controller.dispose();
  });

  test('降级后重选失败音质使用新地址，加载超时后恢复播放', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-quality-retry-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = RetryingQualityRuntime();
    final player = RetryingQualityPlayer()..failLoad.add('flac');
    final controller = MusicController(
      player: player,
      runtime: runtime,
      audioCache: QualityTestAudioCache(directory: () async => dir),
      sourceLoadTimeout: const Duration(milliseconds: 30),
    );
    await controller.initialize();
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      qualities: ['320k', 'flac'],
      platforms: [
        CeruProvider(
          id: 'test',
          name: 'Test',
          protocols: ['music.resolve@1'],
          qualities: ['320k', 'flac'],
        ),
      ],
    );
    controller.sources = [source];
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      'flac',
    );
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '1',
    }, sourceId: 'fixture');
    await controller.play(song);
    expect(controller.currentSongQuality, '320k');
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      '320k',
    );
    player.currentPosition = const Duration(seconds: 42);
    player.failLoad.clear();
    player.hangFlac = true;
    final stopsBeforeRetry = player.stopCount;
    await controller.selectSongQuality('flac');
    expect(player.stopCount, stopsBeforeRetry + 1);
    expect(controller.resolvingSong, isNull);
    expect(controller.currentSongQuality, '320k');
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      '320k',
    );
    expect(controller.playbackError, isNull);
    expect(player.lastInitialPosition, const Duration(seconds: 42));
    expect(player.playing, isTrue);
    expect(player.flacUrls[1], isNot(player.flacUrls[0]));
    player.hangFlac = false;
    await controller.selectSongQuality('flac');
    expect(controller.currentSongQuality, 'flac');
    expect(player.flacUrls[2], isNot(player.flacUrls[1]));
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      'flac',
    );
    controller.dispose();
  });

  test('播放过程中报错时切换音质并保留进度，全部失败后停止重试', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp(
      'rengar-stream-fallback-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = SwitchingRuntime();
    final player = SwitchingPlayer();
    final controller = MusicController(player: player, runtime: runtime);
    final switches = <({String unavailable, String selected, String source})>[];
    final switchSubscription = controller.qualitySwitches.listen(switches.add);
    addTearDown(switchSubscription.cancel);
    await controller.initialize();
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      qualities: ['128k', '320k', 'flac'],
      platforms: [
        CeruProvider(
          id: 'test',
          name: 'Test',
          protocols: ['music.resolve@1'],
          qualities: ['128k', '320k', 'flac'],
        ),
      ],
    );
    controller.sources = [source];
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      '320k',
    );
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '1',
    }, sourceId: 'fixture');
    await controller.play(song);
    player.currentPosition = const Duration(seconds: 25);
    player.errors.add(PlayerException(1, 'error', 0));
    for (var i = 0; i < 100 && controller.currentSongQuality != '128k'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    // Wait for the new source to finish loading before emitting another error.
    for (var i = 0; i < 100 && controller.resolvingSong != null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(controller.currentSongQuality, '128k');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(switches, [(unavailable: '320k', selected: '128k', source: 'test')]);
    expect(player.lastInitialPosition, const Duration(seconds: 25));
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      '128k',
    );
    runtime.failResolve.add('flac');
    player.errors.add(PlayerException(1, 'error', 0));
    for (var i = 0; i < 100 && controller.playbackError == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(runtime.qualities, ['320k', '128k', 'flac']);
    expect(controller.playbackError, isNotNull);
    expect(switches, hasLength(1));
    runtime.failResolve.clear();
    await controller.togglePlayback();
    expect(runtime.qualities, ['320k', '128k', 'flac', '128k']);
    expect(controller.playbackError, isNull);
    expect(controller.currentSongQuality, '128k');
    expect(player.playing, isTrue);
    expect(
      controller.qualityForPlatform(source, source.platforms.single),
      '128k',
    );
    controller.dispose();
  });

  test('播放器连续启动失败时继续尝试剩余音质', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-play-fallback-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = SwitchingRuntime();
    final player = SwitchingPlayer()..failPlay.addAll(['320k', '128k']);
    final controller = MusicController(player: player, runtime: runtime);
    final switches = <({String unavailable, String selected, String source})>[];
    final switchSubscription = controller.qualitySwitches.listen(switches.add);
    addTearDown(switchSubscription.cancel);
    await controller.initialize();
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      qualities: ['128k', '320k', 'flac'],
      platforms: [
        CeruProvider(
          id: 'test',
          name: 'Test',
          protocols: ['music.resolve@1'],
          qualities: ['128k', '320k', 'flac'],
        ),
      ],
    );
    controller.sources = [source];
    await controller.selectPlatformQuality(
      source,
      source.platforms.single,
      '320k',
    );
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '1',
    }, sourceId: 'fixture');
    await controller.play(song);
    for (var i = 0; i < 100 && controller.currentSongQuality != 'flac'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(runtime.qualities, ['320k', '128k', 'flac']);
    expect(controller.currentSongQuality, 'flac');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(switches, [(unavailable: '320k', selected: 'flac', source: 'test')]);
    expect(controller.playbackError, isNull);
    controller.dispose();
  });

  test('每首歌读取所属平台默认音质，单曲切换不影响其他平台', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-platform-play-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    const script = """
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"Test","provides":{"providers":[
{"id":"tx","name":"QQ","protocols":["music.resolve@1"],"qualities":["128k","320k","flac"]},
{"id":"wy","name":"网易","protocols":["music.resolve@1"],"qualities":["64k","128k","hires"]}]}};
exports.activate = async ctx => {};
""";
    await File('${sourceDir.path}/fixture.js').writeAsString(script);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = SwitchingRuntime();
    final player = SwitchingPlayer();
    final controller = MusicController(player: player, runtime: runtime);
    await controller.initialize();
    const tx = CeruProvider(
      id: 'tx',
      name: 'QQ',
      protocols: ['music.resolve@1'],
      qualities: ['128k', '320k', 'flac'],
    );
    const wy = CeruProvider(
      id: 'wy',
      name: '网易',
      protocols: ['music.resolve@1'],
      qualities: ['64k', '128k', 'hires'],
    );
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      platforms: [tx, wy],
    );
    controller.sources = [source];
    await controller.selectPlatformQuality(source, tx, 'flac');
    await controller.selectPlatformQuality(source, wy, '64k');
    Song makeSong(String id, String provider) => Song.fromCeru({
      'ref': {'id': id, 'providerId': provider},
      'title': id,
    }, sourceId: 'fixture');
    final first = makeSong('1', 'tx');
    final second = makeSong('2', 'wy');
    await controller.play(first, songs: [first, second]);
    expect(runtime.qualities.last, 'flac');
    await controller.selectSongQuality('128k');
    expect(runtime.qualities.last, '128k');
    expect(controller.qualityForPlatform(source, tx), '128k');
    await controller.nextTrack();
    expect(runtime.qualities.last, '64k');
    expect(controller.currentSongQualities, ['64k', '128k', 'hires']);
    expect(controller.qualityForPlatform(source, wy), '64k');
    controller.dispose();
  });

  test('恢复暂停的歌曲后仍可切换单曲音质并保留进度', () async {
    final dir = await Directory.systemTemp.createTemp(
      'rengar-restored-quality-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    const platform = CeruProvider(
      id: 'test',
      name: 'Test',
      protocols: ['music.resolve@1'],
      qualities: ['128k', '320k', 'flac'],
    );
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      platforms: [platform],
    );
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '歌曲',
    }, sourceId: 'fixture');
    final songs = LocalPlaylist(
      id: 'queue',
      name: '',
      songs: [song],
    ).toJson()['songs'];
    SharedPreferences.setMockInitialValues({
      'sources': [jsonEncode(source.toJson())],
      'playback_queue': jsonEncode({
        'version': 1,
        'songs': songs,
        'index': 0,
        'positionMs': 42000,
      }),
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = SwitchingRuntime();
    final player = SwitchingPlayer();
    final controller = MusicController(player: player, runtime: runtime);
    await controller.initialize();
    expect(controller.currentSongQuality, '320k');
    expect(player.isPlaying, isFalse);
    await controller.selectSongQuality('128k');
    expect(runtime.qualities, ['128k']);
    expect(player.lastInitialPosition, const Duration(seconds: 42));
    expect(player.isPlaying, isFalse);
    expect(
      controller.qualityForPlatform(
        controller.sources.single,
        controller.sources.single.platforms.single,
      ),
      '128k',
    );
    controller.dispose();
  });

  test('自动回退过程中切歌不会让旧结果覆盖新歌曲', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-fallback-race-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = SlowFallbackRuntime();
    final controller = MusicController(player: FakePlayer(), runtime: runtime);
    final switches = <({String unavailable, String selected, String source})>[];
    final switchSubscription = controller.qualitySwitches.listen(switches.add);
    addTearDown(switchSubscription.cancel);
    await controller.initialize();
    const platform = CeruProvider(
      id: 'test',
      name: 'Test',
      protocols: ['music.resolve@1'],
      qualities: ['128k', '320k', 'flac'],
    );
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      platforms: [platform],
    );
    controller.sources = [source];
    Song makeSong(String id) => Song.fromCeru({
      'ref': {'id': id, 'providerId': 'test'},
      'title': id,
    }, sourceId: 'fixture');
    final first = makeSong('1');
    final second = makeSong('2');
    final pending = controller.play(first, songs: [first, second]);
    for (var i = 0; i < 100 && runtime.requests.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(runtime.requests, [('1', '320k'), ('1', '128k')]);
    await controller.selectPlatformQuality(source, platform, 'flac');
    await controller.playQueueIndex(1);
    runtime.pending.complete({
      'ok': true,
      'url': 'https://example.com/old.mp3',
    });
    await pending;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(switches, isEmpty);
    expect(controller.current?.id, '2');
    expect(controller.currentSongQuality, 'flac');
    expect(controller.qualityForPlatform(source, platform), 'flac');
    expect(controller.playbackError, isNull);
    controller.dispose();
  });

  test('自动降级等待期间修改平台音质，不覆盖较新的选择', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-quality-change-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const platform = CeruProvider(
      id: 'test',
      name: 'Test',
      protocols: ['music.resolve@1'],
      qualities: ['128k', '320k', 'flac'],
    );
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      platforms: [platform],
    );
    final runtime = SlowFallbackRuntime();
    final controller = MusicController(player: FakePlayer(), runtime: runtime);
    await controller.initialize();
    controller.sources = [source];
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '1',
    }, sourceId: 'fixture');
    final pending = controller.play(song);
    while (runtime.requests.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await controller.selectPlatformQuality(source, platform, 'flac');
    runtime.pending.complete({'ok': true, 'url': 'https://example.com/1.mp3'});
    await pending;
    expect(controller.currentSongQuality, '128k');
    expect(controller.qualityForPlatform(source, platform), 'flac');
    controller.dispose();
  });

  test('自动降级加载时手动选音质会取消旧结果并继续播放', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp(
      'rengar-manual-fallback-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const platform = CeruProvider(
      id: 'test',
      name: 'Test',
      protocols: ['music.resolve@1'],
      qualities: ['128k', '320k', 'flac'],
    );
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      platforms: [platform],
    );
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '1',
    }, sourceId: 'fixture');
    for (final selected in ['flac', '128k']) {
      SharedPreferences.setMockInitialValues({});
      final runtime = SlowFallbackRuntime();
      final player = FakePlayer();
      final controller = MusicController(
        player: player,
        runtime: runtime,
        audioCache: UnavailableAudioCache(),
      );
      final switches =
          <({String unavailable, String selected, String source})>[];
      final subscription = controller.qualitySwitches.listen(switches.add);
      await controller.initialize();
      controller.sources = [source];
      final original = controller.play(song);
      for (var i = 0; i < 100 && runtime.requests.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(runtime.requests, [('1', '320k'), ('1', '128k')]);
      expect(controller.currentSongQuality, '128k');
      await controller.selectSongQuality(selected);
      expect(controller.currentSongQuality, selected);
      runtime.pending.complete(
        selected == '128k'
            ? {'ok': true, 'url': 'https://example.com/1.mp3'}
            : {'ok': false},
      );
      await original;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(player.playing, isTrue);
      expect(controller.currentSongQuality, selected);
      expect(controller.qualityForPlatform(source, platform), selected);
      expect(controller.playbackError, isNull);
      expect(switches, isEmpty);
      await subscription.cancel();
      controller.dispose();
    }
  });

  test('连续手动切换加载中的音质保留暂停状态和原进度', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-manual-quality-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(
      plugin.replaceFirst(
        '"music.search@1","music.resolve@1"]',
        '"music.search@1","music.resolve@1"],"qualities":["128k","320k","flac"]',
      ),
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const platform = CeruProvider(
      id: 'test',
      name: 'Test',
      protocols: ['music.resolve@1'],
      qualities: ['128k', '320k', 'flac'],
    );
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      platforms: [platform],
    );
    final runtime = PendingQualityRuntime();
    final player = SwitchingPlayer();
    final controller = MusicController(
      player: player,
      runtime: runtime,
      audioCache: UnavailableAudioCache(),
    );
    await controller.initialize();
    controller.sources = [source];
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '1',
    }, sourceId: 'fixture');
    Future<void> waitForRequests(int count) async {
      for (var i = 0; i < 100 && runtime.requests.length < count; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(runtime.requests.length, count);
    }

    final first = controller.play(song);
    await waitForRequests(1);
    runtime.requests[0].$2.complete({
      'ok': true,
      'url': 'https://example.com/first',
    });
    await first;
    player.currentPosition = const Duration(seconds: 42);
    await controller.togglePlayback();
    final oldSwitch = controller.selectSongQuality('flac');
    expect(controller.currentSongQuality, 'flac');
    expect(controller.currentSongQualities, ['128k', '320k', 'flac']);
    await waitForRequests(2);
    player.currentPosition = Duration.zero;
    final newSwitch = controller.selectSongQuality('128k');
    expect(controller.currentSongQuality, '128k');
    await waitForRequests(3);
    runtime.requests[2].$2.complete({
      'ok': true,
      'url': 'https://example.com/new',
    });
    await newSwitch;
    runtime.requests[1].$2.complete({'ok': false});
    await oldSwitch;
    expect(player.lastInitialPosition, const Duration(seconds: 42));
    expect(player.playing, isFalse);
    expect(controller.currentSongQuality, '128k');
    expect(controller.qualityForPlatform(source, platform), '128k');
    expect(controller.playbackError, isNull);
    controller.dispose();
  });

  test('搜索结果经插件解析后播放，切歌、重试及播放完成时续播', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-playback-');
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(plugin);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    final player = FakePlayer();
    final controller = MusicController(player: player);
    await controller.initialize();
    controller.sources = [
      const MusicSource(
        id: 'fixture',
        name: 'Test',
        version: '1',
        author: '',
        pluginId: 'test.plugin',
      ),
    ];
    Song song(String id) => Song.fromCeru({
      'ref': {
        'id': id,
        'providerId': 'test',
        'kind': 'track',
        'data': {'token': 'original'},
      },
      'title': id,
    }, sourceId: 'fixture');
    final first = song('1');
    final bad = song('bad');
    final next = song('2');
    await controller.play(first, songs: [first, bad, next]);
    expect(controller.current, first);
    expect(player.loaded.single.uri.toString(), 'https://example.com/1.mp3');
    expect(player.loaded.single.headers, {'X-Test': 'value'});
    expect(player.isPlaying, isTrue);
    await controller.togglePlayback();
    expect(player.isPlaying, isFalse);
    await controller.playQueueIndex(1);
    expect(controller.playbackError, '歌曲不存在或当前地区无法播放');
    expect(controller.current, bad);
    expect(controller.queueIndex, 1);
    await controller.playQueueIndex(2);
    expect(controller.current, next);
    expect(controller.playbackError, isNull);
    await controller.playQueueIndex(0);
    player.states.add(ProcessingState.completed);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(controller.playbackError, '歌曲不存在或当前地区无法播放');
    expect(controller.failedQueueIndex, 1);
    final http = song('http');
    await controller.play(http);
    expect(controller.current, http);
    expect(player.loaded.last.uri.toString(), 'http://example.com/song.mp3');
    expect(player.loaded.last.headers, {'Referer': 'https://example.com/'});
    await controller.play(song('invalid'));
    expect(controller.playbackError, '音源没有返回有效的 HTTP 或 HTTPS 播放地址');
    expect(controller.current?.id, 'invalid');
    expect(controller.queue.single.id, 'invalid');
    controller.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
  });

  test('切歌时先显示新歌，解析失败后保留新歌并可重试', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-failed-track-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(plugin);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = FakePlayer();
    final runtime = DelayedRuntime();
    final controller = MusicController(player: player, runtime: runtime);
    await controller.initialize();
    controller.sources = [
      const MusicSource(
        id: 'fixture',
        name: 'Test',
        version: '',
        author: '',
        pluginId: 'test.plugin',
      ),
    ];
    const first = Song(
      id: '1',
      title: '上一首',
      artist: '',
      source: 'test',
      url: 'https://example.com/1.mp3',
    );
    final second = Song.fromCeru({
      'ref': {'id': '2', 'providerId': 'test'},
      'title': '新歌',
    }, sourceId: 'fixture');
    const third = Song(
      id: '3',
      title: '下一首',
      artist: '',
      source: 'test',
      url: 'https://example.com/3.mp3',
    );
    await controller.play(first, songs: [first, second, third]);
    expect(player.playing, isTrue);
    final pending = controller.playQueueIndex(1);
    expect(controller.current, second);
    expect(controller.resolvingSong, second);
    expect(controller.queueIndex, 1);
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    runtime.requests['2']!.complete({'ok': false});
    await pending;
    expect(controller.current, second);
    expect(controller.resolvingSong, isNull);
    expect(controller.failedQueueIndex, 1);
    expect(controller.playbackError, isNotNull);
    expect(player.playing, isFalse);
    runtime.requests.remove('2');
    final retry = controller.retryPlayback();
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    runtime.requests['2']!.complete({
      'ok': true,
      'url': 'https://example.com/2.mp3',
    });
    await retry;
    expect(controller.current, second);
    expect(controller.playbackError, isNull);
    expect(player.playing, isTrue);
    await controller.nextTrack();
    expect(controller.current, third);
    controller.dispose();
  });

  test('快速切歌时，较晚返回的旧解析结果不会覆盖新选择', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-race-');
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(plugin);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    final player = FakePlayer();
    final runtime = DelayedRuntime();
    final controller = MusicController(player: player, runtime: runtime);
    await controller.initialize();
    controller.sources = [
      const MusicSource(
        id: 'fixture',
        name: 'Test',
        version: '1',
        author: '',
        pluginId: 'test.plugin',
      ),
    ];
    Song song(String id) => Song.fromCeru({
      'ref': {'id': id, 'providerId': 'test', 'kind': 'track'},
      'title': id,
    }, sourceId: 'fixture');
    final first = song('1');
    final second = song('2');
    final pendingFirst = controller.play(first);
    while (!runtime.requests.containsKey('1')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    final pendingSecond = controller.play(second);
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    runtime.requests['2']!.complete({
      'ok': true,
      'url': 'https://example.com/2.mp3',
    });
    await pendingSecond;
    runtime.requests['1']!.complete({
      'ok': true,
      'url': 'https://example.com/1.mp3',
    });
    await pendingFirst;
    expect(controller.current, second);
    expect(player.loaded.single.uri.toString(), 'https://example.com/2.mp3');
    controller.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
  });

  test('连续跳歌会取消旧解析并以待加载歌曲为导航位置', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-skip-');
    final sourceDir = await Directory('${dir.path}/sources').create();
    await File('${sourceDir.path}/fixture.js').writeAsString(plugin);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    final player = FakePlayer();
    final runtime = DelayedRuntime();
    final controller = MusicController(player: player, runtime: runtime);
    await controller.initialize();
    controller.sources = [
      const MusicSource(
        id: 'fixture',
        name: 'Test',
        version: '1',
        author: '',
        pluginId: 'test.plugin',
      ),
    ];
    Song online(String id) => Song.fromCeru({
      'ref': {'id': id, 'providerId': 'test', 'kind': 'track'},
      'title': id,
    }, sourceId: 'fixture');
    final first = Song(
      id: '1',
      title: '1',
      artist: '',
      source: 'test',
      url: 'https://example.com/1.mp3',
    );
    final songs = [first, online('2'), online('3')];
    await controller.play(first, songs: songs);
    final secondRequest = controller.nextTrack();
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(controller.canSkipTracks, isTrue);
    final thirdRequest = controller.nextTrack();
    expect(runtime.tokens['2']!.isCancelled, isTrue);
    while (!runtime.requests.containsKey('3')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(controller.resolvingSong?.id, '3');
    runtime.requests['3']!.complete({
      'ok': true,
      'url': 'https://example.com/3.mp3',
    });
    await thirdRequest;
    runtime.requests['2']!.complete({
      'ok': true,
      'url': 'https://example.com/2.mp3',
    });
    await secondRequest;
    expect(controller.current?.id, '3');
    expect(player.loaded.map((source) => source.uri.path), [
      '/1.mp3',
      '/3.mp3',
    ]);
    controller.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
  });

  test('播放下载歌曲时直接加载本地文件，不请求在线音源', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-local-play-');
    addTearDown(() => dir.delete(recursive: true));
    final downloadDir = await Directory('${dir.path}/RengarMusic').create();
    const song = Song(
      id: '1',
      title: '本地歌曲',
      artist: '歌手',
      source: 'test',
      sourceId: 'fixture',
    );
    final task = DownloadTask(id: '123', song: song, quality: 'flac')
      ..status = DownloadStatus.completed
      ..fileName = '123.mp3'
      ..received = 6;
    await File('${downloadDir.path}/123.mp3').writeAsString('audio');
    await File('${downloadDir.path}/123.cover').writeAsString('cover');
    await File('${downloadDir.path}/123.lyrics.json').writeAsString(
      jsonEncode({
        'lines': [
          {'startTimeMs': 1000, 'text': '本地歌词'},
        ],
      }),
    );
    final storage = MusicStorage();
    await storage.saveDownloads({
      'version': 1,
      'tasks': [task.toJson()],
    });
    final downloads = DownloadManager(
      storage: storage,
      directory: () async => dir,
      resolve: (_, _) async => throw StateError('should not resolve online'),
    );
    final player = FakePlayer();
    final controller = MusicController(
      player: player,
      storage: storage,
      downloadManager: downloads,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await controller.initialize();
    expect(controller.addDownloadToQueue(task), 0);
    await Future<void>.delayed(Duration.zero);
    expect((await storage.readPlaybackQueue())?['localDownloadIds'], ['123']);
    await controller.playQueueIndex(0);
    expect(player.loaded.single.uri, File('${downloadDir.path}/123.mp3').uri);
    player.loaded.clear();
    expect(await controller.playDownload(task), isTrue);
    expect(player.loaded, hasLength(1));
    expect(player.loaded.single.uri, File('${downloadDir.path}/123.mp3').uri);
    expect(
      controller.current?.cover,
      File('${downloadDir.path}/123.cover').uri.toString(),
    );
    expect(
      (player.loaded.single.tag as MediaItem).artUri,
      File('${downloadDir.path}/123.cover').uri,
    );
    await controller.loadLyrics();
    expect(controller.lyrics.single.content, '本地歌词');
    expect(controller.playbackError, isNull);
    await Future<void>.delayed(Duration.zero);
    expect((await storage.readPlaybackQueue())?['localDownloadIds'], ['123']);
    controller.dispose();

    final restoredDownloads = DownloadManager(
      storage: storage,
      directory: () async => dir,
      resolve: (_, _) async => throw StateError('should not resolve online'),
    );
    final restoredPlayer = FakePlayer();
    final restored = MusicController(
      player: restoredPlayer,
      storage: storage,
      downloadManager: restoredDownloads,
    );
    await restored.initialize();
    await restored.playQueueIndex(0);
    await restored.loadLyrics();
    expect(
      restoredPlayer.loaded.single.uri,
      File('${downloadDir.path}/123.mp3').uri,
    );
    expect(
      restored.current?.cover,
      File('${downloadDir.path}/123.cover').uri.toString(),
    );
    expect(restored.lyrics.single.content, '本地歌词');
    restored.dispose();
  });
}
