import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music.dart';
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
    loaded.add(audioSource as UriAudioSource);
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

  test('播放时传递选中的音质，平台不支持时使用该平台第一个音质', () async {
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
    await controller.initialize();
    const source = MusicSource(
      id: 'fixture',
      name: 'Test',
      version: '',
      author: '',
      pluginId: 'test.plugin',
      qualities: ['128k', 'flac', 'hires'],
    );
    controller.sources = [source];
    final song = Song.fromCeru({
      'ref': {'id': '1', 'providerId': 'test'},
      'title': '歌曲',
    }, sourceId: 'fixture');
    await controller.selectQuality(source, 'flac');
    await controller.play(song);
    await controller.selectQuality(source, 'hires');
    await controller.play(song);
    expect(runtime.qualities, ['flac', '128k']);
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
    expect(controller.current, first);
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
    expect(controller.current, isNull);
    expect(controller.queue.single.id, 'invalid');
    controller.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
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
}
