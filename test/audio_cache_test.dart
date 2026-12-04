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
    await expectLater(
      cache.source(file: file, uri: Uri.parse('https://example.com/audio')),
      throwsA(isA<AudioCacheInvalidated>()),
    );
  });

  test('完整缓存可在无网络时再次读取', () async {
    final root = await Directory.systemTemp.createTemp('music-hit-');
    addTearDown(() => root.delete(recursive: true));
    final cache = AudioCache(directory: () async => root);
    final file = await cache.fileFor(['source', 'song']);
    await file.writeAsBytes([1, 2, 3, 4]);
    await File('${file.path}.mime').writeAsString('audio/mpeg');
    final source = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:1/unavailable'),
    );
    final response = await source.request();
    expect(await response.stream.expand((chunk) => chunk).toList(), [
      1,
      2,
      3,
      4,
    ]);
  });

  test('服务器将 FLAC 标为 Ogg 时，播放和缓存重用都使用真实格式', () async {
    final oldOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = oldOverrides);
    final root = await Directory.systemTemp.createTemp('music-flac-mime-');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bytes = [0x66, 0x4c, 0x61, 0x43, ...List<int>.filled(32, 7)];
    var requests = 0;
    server.listen((request) async {
      requests++;
      request.response.headers.contentType = ContentType('audio', 'x-ogg');
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });
    final cache = AudioCache(directory: () async => root);
    final file = await cache.fileFor(['tx', 'song', 'flac']);
    final source = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
    );
    final first = await source
        .request(0, 2)
        .timeout(const Duration(seconds: 5));
    expect(first.contentType, 'audio/flac');
    await first.stream.drain<void>();
    final response = await source.request().timeout(const Duration(seconds: 5));
    expect(response.contentType, 'audio/flac');
    expect(await response.stream.expand((chunk) => chunk).toList(), bytes);
    for (var i = 0; i < 50 && !await file.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(await file.readAsBytes(), bytes);
    await server.close(force: true);

    final replay = await AudioCache(directory: () async => root)
        .source(file: file, uri: Uri.parse('http://127.0.0.1:1/unavailable'));
    final initial = await replay.request(0, 2);
    expect(initial.contentType, 'audio/flac');
    expect(
      await initial.stream.expand((chunk) => chunk).toList(),
      bytes.sublist(0, 2),
    );
    final ranged = await replay.request(4, 12);
    expect(ranged.contentType, 'audio/flac');
    expect(ranged.offset, 4);
    expect(
      await ranged.stream.expand((chunk) => chunk).toList(),
      bytes.sublist(4, 12),
    );
    expect(requests, 1);
  });

  test('其他容器按实际文件类型识别，未知格式保留服务器类型', () async {
    final root = await Directory.systemTemp.createTemp('music-other-mime-');
    addTearDown(() => root.delete(recursive: true));
    final cache = AudioCache(directory: () async => root);
    final fixtures = <(String, List<int>, String)>[
      ('mp4', [0, 0, 0, 16, 0x66, 0x74, 0x79, 0x70, 0, 0, 0, 0], 'audio/mp4'),
      (
        'wav',
        [0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x41, 0x56, 0x45],
        'audio/wav',
      ),
      ('ogg', [0x4f, 0x67, 0x67, 0x53, 0, 0, 0, 0, 0, 0, 0, 0], 'audio/ogg'),
      ('unknown', [1, 2, 3, 4], 'application/octet-stream'),
    ];
    for (final (name, bytes, expected) in fixtures) {
      final file = await cache.fileFor(['platform', name]);
      await file.writeAsBytes(bytes);
      await File('${file.path}.mime').writeAsString('application/octet-stream');
      final source = await cache.source(
        file: file,
        uri: Uri.parse('https://example.com/audio'),
      );
      final response = await source.request();
      expect(response.contentType, expected, reason: name);
      expect(await response.stream.expand((chunk) => chunk).toList(), bytes);
    }
  });

  for (final (start, end, supportsRanges) in [
    (0, 2, true),
    (4, 8, true),
    (0, 2, false),
  ]) {
    test('音频下载时范围 $start-$end 不阻塞，支持范围请求：$supportsRanges', () async {
      final oldOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = oldOverrides);
      final root = await Directory.systemTemp.createTemp('music-probe-');
      addTearDown(() => root.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final finish = Completer<void>();
      final bytes = [0x66, 0x4c, 0x61, 0x43, ...List<int>.filled(65532, 7)];
      server.listen((request) async {
        request.response.headers.contentType = ContentType('audio', 'x-ogg');
        if (supportsRanges) {
          request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        }
        request.response.contentLength = bytes.length;
        request.response.add(bytes.sublist(0, 16384));
        await request.response.flush();
        await finish.future;
        request.response.add(bytes.sublist(16384));
        await request.response.close();
      });
      addTearDown(() {
        if (!finish.isCompleted) finish.complete();
      });
      final cache = AudioCache(directory: () async => root);
      final file = await cache.fileFor(['tx', 'streaming', 'flac']);
      final source = await cache.source(
        file: file,
        uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
      );
      final first = await source
          .request(start, end)
          .timeout(const Duration(seconds: 2));
      expect(first.contentType, 'audio/flac');
      expect(first.rangeRequestsSupported, supportsRanges);
      final body = first.stream.expand((chunk) => chunk).toList();
      if (supportsRanges) {
        expect(await body, bytes.sublist(start, end));
      }
      finish.complete();
      if (!supportsRanges) expect(await body, bytes);
      for (var i = 0; i < 100 && !await file.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(await file.exists(), isTrue);
    });
  }

  test('音频流完整写入后可在无网络时重用', () async {
    final oldOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = oldOverrides);
    final root = await Directory.systemTemp.createTemp('music-written-');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      requests++;
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = 4;
      request.response.add([1, 2, 3, 4]);
      await request.response.close();
    });
    final cache = AudioCache(directory: () async => root);
    final file = await cache.fileFor(['source', 'song']);
    final source = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
    );
    final response = await source.request().timeout(const Duration(seconds: 5));
    expect(
      await response.stream
          .expand((chunk) => chunk)
          .toList()
          .timeout(const Duration(seconds: 5)),
      [1, 2, 3, 4],
    );
    for (var i = 0; i < 50 && !await file.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
    await server.close(force: true);
    final cached = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:1/unavailable'),
    );
    final replay = await cached.request();
    expect(await replay.stream.expand((chunk) => chunk).toList(), [1, 2, 3, 4]);
    expect(requests, 1);
  });

  test('播放时清空不干扰进行中的音频流，也不会恢复已清空的缓存', () async {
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

  test('清空缓存时保留尚未读取完的响应，读取结束后再清理', () async {
    final root = await Directory.systemTemp.createTemp('music-pending-');
    addTearDown(() => root.delete(recursive: true));
    final cache = AudioCache(directory: () async => root);
    final file = await cache.fileFor(['source', 'song']);
    await file.writeAsBytes([1, 2, 3, 4]);
    final source = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:1/unavailable'),
    );
    final response = await source.request();
    await cache.clear();
    expect(await file.exists(), isTrue);
    expect(await response.stream.expand((chunk) => chunk).toList(), [
      1,
      2,
      3,
      4,
    ]);
    for (var i = 0; i < 50 && await file.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(await file.exists(), isFalse);
  });
}
