import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('缺少范围响应头的音源仍可从正在下载的缓存读取指定范围', () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('audio-range-test');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final release = Completer<void>();
    final bytes = List<int>.generate(1024 * 1024, (i) => i % 256);
    server.listen((request) async {
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = bytes.length;
      for (var offset = 0; offset < bytes.length; offset += 4096) {
        request.response.add(bytes.sublist(offset, offset + 4096));
        await request.response.flush();
        if (!release.isCompleted) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }
      await request.response.close();
    });
    final cache = AudioCache(directory: () async => directory);
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      cache.dispose();
      await server.close(force: true);
      await directory.delete(recursive: true);
    });
    final file = await cache.fileFor(['range']);
    final source = await cache.source(
      file: file,
      uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
    );
    final response = await source
        .request(100, 120)
        .timeout(const Duration(seconds: 5));
    expect(response.rangeRequestsSupported, isTrue);
    expect(response.sourceLength, bytes.length);
    expect(response.offset, 100);
    expect(response.contentLength, 20);
    expect(
      await response.stream.expand((chunk) => chunk).toList(),
      bytes.sublist(100, 120),
    );
    release.complete();
    await () async {
      while (!await file.exists()) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }().timeout(const Duration(seconds: 5));
    final cached = await source.request(300, 320);
    expect(cached.rangeRequestsSupported, isTrue);
    expect(
      await cached.stream.expand((chunk) => chunk).toList(),
      bytes.sublist(300, 320),
    );
  });
}
