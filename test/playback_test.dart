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

class DelayedRuntime extends CeruRuntime {
  final requests = <String, Completer<Map<String, dynamic>>>{};

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
  }) => requests.putIfAbsent(resource['id'] as String, Completer.new).future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
}
