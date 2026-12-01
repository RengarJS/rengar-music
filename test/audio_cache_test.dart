// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('缓存按音源、歌曲和音质隔离，清空后重新创建且保留下载', () async {
    final root = await Directory.systemTemp.createTemp('music-cache-');
    addTearDown(() => root.delete(recursive: true));
    final cache = AudioCache(directory: () async => root);
    final file = await cache.fileFor(['source', 'provider', 'song', 'flac']);
    final otherQuality = await cache.fileFor([
      'source',
      'provider',
      'song',
      '128k',
    ]);
    final otherSource = await cache.fileFor([
      'other',
      'provider',
      'song',
      'flac',
    ]);
    expect({file.path, otherQuality.path, otherSource.path}.length, 3);
    await file.writeAsString('audio');
    final downloads = await Directory('${root.path}/downloads').create();
    final download = await File('${downloads.path}/song.mp3')
        .writeAsString('download');
    expect(
      (await AudioCache(directory: () async => root)
              .fileFor(['source', 'provider', 'song', 'flac']))
          .path,
      file.path,
    );
    await cache.clear();
    expect(await file.exists(), isFalse);
    expect(await download.readAsString(), 'download');
    final fresh = await cache.fileFor(['source', 'provider', 'song', 'flac']);
    expect(fresh.path, isNot(file.path));
    expect(await fresh.exists(), isFalse);
  });

  test('播放时接收音频并缓存，再次读取无需网络；清空不干扰进行中的播放', () async {
    final oldOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = oldOverrides);
    final root = await Directory.systemTemp.createTemp('music-stream-');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    final started = Completer<void>();
    final finish = Completer<void>();
    server.listen((request) async {
      requests++;
      expect(request.headers.value('x-test'), 'header');
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = 6;
      request.response.add([1, 2, 3]);
      await request.response.flush();
      started.complete();
      await finish.future;
      request.response.add([4, 5, 6]);
      await request.response.close();
    });
    final cache = AudioCache(directory: () async => root);
    final file = await cache.fileFor(['source', 'song']);
    final source = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
      headers: {'x-test': 'header'},
    );
    final responseFuture = source.request();
    await started.future.timeout(const Duration(seconds: 5));
    await cache.clear();
    finish.complete();
    final response = await responseFuture.timeout(const Duration(seconds: 5));
    final bytes = response.stream.expand((chunk) => chunk).toList();
    expect(await bytes.timeout(const Duration(seconds: 5)), [1, 2, 3, 4, 5, 6]);
    // The cleared generation cannot become visible again after the stream ends.
    final fresh = await cache.fileFor(['source', 'song']);
    expect(await fresh.exists(), isFalse);
    expect(requests, 1);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
}
