import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_stream.dart';
import 'package:rengar_music/core/plugin_worker.dart';
import 'package:rengar_music/core/request_retry.dart';
import 'package:rengar_music/core/source_download.dart';

class _FakeWorker extends Fake implements PluginWorker {
  final qualities = <Object?>[];
  @override
  bool get isAlive => true;
  @override
  Future<void> close() async {}
  @override
  Future<Map<String, dynamic>> open(
    String script,
    String workerSource, {
    Future<void>? cancelled,
  }) async => {
    'manifest': {
      'apiVersion': 1,
      'id': 'test',
      'name': 'Test',
      'version': '1',
      'providers': [
        {
          'id': 'tone',
          'name': 'Tone',
          'capabilities': ['music.resolve'],
        },
      ],
    },
    'methods': ['resolve'],
  };
  @override
  Future<Map<String, dynamic>> send(
    Map<String, dynamic> message, {
    Future<void>? cancelled,
  }) async {
    qualities.add(message['params']['quality']);
    return {
      'result': <String, dynamic>{
        if (qualities.length < 3)
          'error': {'code': 'NOT_FOUND'}
        else
          'url': 'https://example.org/audio',
      },
    };
  }
}

class _HttpWorker extends _FakeWorker {
  _HttpWorker(this.url);
  final String url;
  @override
  Future<Map<String, dynamic>> send(
    Map<String, dynamic> message, {
    Future<void>? cancelled,
  }) async {
    if (message['type'] == 'start') {
      return {
        'requests': [
          {'url': url},
        ],
      };
    }
    return {
      'result': <String, dynamic>{
        'error': {'code': 'NOT_FOUND'},
      },
    };
  }
}

class _Storage extends Fake implements MusicStorage {
  @override
  Future<Map<String, dynamic>?> readDownloads() async => null;
  @override
  Future<void> saveDownloads(Map<String, dynamic> value) async {}
}

void main() {
  test('解析诊断只记录 HTTP 状态和数字业务码，不记录响应内容', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response.write('{"code":403,"token":"private-value"}');
      request.response.close();
    });
    final original = PluginEngine.createWorker;
    PluginEngine.createWorker = () =>
        _HttpWorker('http://127.0.0.1:${server.port}/resolve');
    addTearDown(() {
      PluginEngine.clearIdleState();
      PluginEngine.createWorker = original;
    });
    final attempts = PluginAttempts(limit: 1);
    await PluginEngine.invoke(
      'diagnostic-test',
      'music.resolve',
      {'provider': 'tone', 'id': '1'},
      Completer<void>().future,
      attempts: attempts,
    );
    expect(attempts.diagnostics, contains('请求1:HTTP 200,业务码=403'));
    expect(attempts.diagnostics.join(), isNot(contains('private-value')));
  });

  test('播放地址请求连接后无响应时超时并结束', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var calls = 0;
    server.listen((request) {
      calls++;
      // Keep the connection open without sending response headers.
    });
    final original = PluginEngine.createWorker;
    PluginEngine.createWorker = () =>
        _HttpWorker('http://127.0.0.1:${server.port}/resolve');
    addTearDown(() {
      PluginEngine.clearIdleState();
      PluginEngine.createWorker = original;
    });
    final (_, result) = await PluginEngine.invoke(
      'timeout-test',
      'music.resolve',
      {'provider': 'tone', 'id': '1'},
      Completer<void>().future,
      attempts: PluginAttempts(limit: 1),
    ).timeout(const Duration(seconds: 12));
    expect(calls, 1);
    expect(result['error'], isNotNull);
  });

  test('解析 HTTP 错误和业务失败共同计数，间隔一秒，最多五次', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var calls = 0;
    final elapsed = Stopwatch();
    server.listen((request) {
      if (calls > 0) {
        expect(elapsed.elapsedMilliseconds, greaterThanOrEqualTo(990));
      }
      elapsed
        ..reset()
        ..start();
      calls++;
      if (calls == 1) request.response.statusCode = 503;
      request.response.close();
    });
    final original = PluginEngine.createWorker;
    PluginEngine.createWorker = () =>
        _HttpWorker('http://127.0.0.1:${server.port}/resolve');
    addTearDown(() {
      PluginEngine.clearIdleState();
      PluginEngine.createWorker = original;
    });
    final result = await const PluginRuntime().resolve(
      script: 'export default {}',
      providerId: 'tone',
      id: '1',
      quality: 'lossless',
    );
    expect(result['ok'], false);
    expect(calls, 5);
  });
  test('下载先返回空文件和 HTTP 失败，第三次写入完整文件且只解析一次', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final directory = await Directory.systemTemp.createTemp('rengar-download-');
    addTearDown(() => directory.delete(recursive: true));
    var calls = 0;
    var resolutions = 0;
    server.listen((request) {
      calls++;
      if (calls == 2) request.response.statusCode = 503;
      if (calls == 3) request.response.add([1, 2, 3]);
      request.response.close();
    });
    final manager = DownloadManager(
      storage: _Storage(),
      directory: () async => directory,
      resolve: (song, quality, _) async {
        resolutions++;
        expect(quality, 'lossless');
        return DownloadAddress('http://127.0.0.1:${server.port}/audio.flac');
      },
    );
    addTearDown(manager.dispose);
    final done = Completer<DownloadTask>();
    manager.addListener(() {
      if (manager.tasks.isEmpty) return;
      final task = manager.tasks.single;
      if (task.status != DownloadStatus.downloading && !done.isCompleted) {
        done.complete(task);
      }
    });
    await manager.enqueue(
      const Song(id: '1', title: 'Song', artist: 'Artist', source: 'test'),
      'lossless',
    );
    final task = await done.future.timeout(const Duration(seconds: 5));
    expect(task.status, DownloadStatus.completed);
    expect(task.received, 3);
    expect(calls, 3);
    expect(resolutions, 1);
    expect(await (await manager.fileFor(task))!.readAsBytes(), [1, 2, 3]);
  });
  test('解析连续失败两次后仍使用相同音质，第三次成功', () async {
    final worker = _FakeWorker();
    final original = PluginEngine.createWorker;
    PluginEngine.createWorker = () => worker;
    addTearDown(() {
      PluginEngine.clearIdleState();
      PluginEngine.createWorker = original;
    });
    final result = await const PluginRuntime().resolve(
      script: 'export default {}',
      providerId: 'tone',
      id: '1',
      quality: 'lossless',
    );
    expect(result['ok'], true);
    expect(worker.qualities, ['lossless', 'lossless', 'lossless']);
  });

  test('超时和明确失败累计三次，串行执行', () async {
    var calls = 0;
    var busy = false;
    await expectLater(
      retryRequest((attempt) async {
        expect(busy, isFalse);
        busy = true;
        calls++;
        await Future<void>.delayed(Duration.zero);
        busy = false;
        if (attempt == 2) throw const HttpException('503');
        throw TimeoutException('timeout');
      }),
      throwsA(isA<TimeoutException>()),
    );
    expect(calls, 3);
  });
  test('取消或数据格式错误不再请求', () async {
    for (final error in [const HttpException('500'), const FormatException()]) {
      var calls = 0;
      await expectLater(
        retryRequest((_) async {
          calls++;
          throw error;
        }, cancelled: () => error is HttpException),
        throwsA(same(error)),
      );
      expect(calls, 1);
    }
  });
  test('下载连续三次 HTTP 失败后停止', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var calls = 0;
    server.listen((request) {
      calls++;
      request.response.statusCode = 503;
      request.response.close();
    });
    await expectLater(
      downloadSource('http://127.0.0.1:${server.port}/source'),
      throwsFormatException,
    );
    expect(calls, 3);
  });
  test('分段音频第二次成功即停止', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var calls = 0;
    server.listen((request) {
      calls++;
      final response = request.response;
      if (calls == 1) {
        response.statusCode = 503;
      } else {
        response.statusCode = 206;
        response.headers.set('content-range', 'bytes 0-2/3');
        response.add([1, 2, 3]);
      }
      response.close();
    });
    final stream = PluginStream(
      uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
      headers: {},
      length: 3,
      contentType: 'audio/mpeg',
      transform: (_, bytes, _) async => bytes,
    );
    addTearDown(stream.cancel);
    expect(await stream.readRange(0, 3).expand((bytes) => bytes).toList(), [
      1,
      2,
      3,
    ]);
    expect(calls, 2);
  });
}
