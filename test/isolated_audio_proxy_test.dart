// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/audio_cache.dart';

Future<void> _requestWhileMainIsBlocked(List<Object> args) async {
  final uri = Uri.parse(args[0] as String);
  final owner = args[1] as SendPort;
  final start = ReceivePort();
  owner.send(start.sendPort);
  await start.first;
  start.close();
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
    final response = await request.close();
    final body = await response.expand((chunk) => chunk).toList();
    owner.send([
      response.statusCode,
      body,
      DateTime.now().microsecondsSinceEpoch,
    ]);
  } finally {
    client.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('隔离的音频代理在主线程被阻塞时仍能读取缓存', () async {
    final root = await Directory.systemTemp.createTemp('isolated-audio-');
    addTearDown(() => root.delete(recursive: true));
    final cache = AudioCache(directory: () async => root);
    addTearDown(cache.dispose);
    final file = await cache.fileFor(['tx', 'song', 'flac']);
    await file.writeAsBytes([0x66, 0x4c, 0x61, 0x43, ...List.filled(60, 7)]);
    await File('${file.path}.mime').writeAsString('audio/x-ogg');
    final source = await cache.isolatedSource(
      file: file,
      uri: Uri.parse('https://example.com/unavailable'),
    );

    final messages = ReceivePort();
    addTearDown(messages.close);
    final client = await Isolate.spawn(_requestWhileMainIsBlocked, [
      source.uri.toString(),
      messages.sendPort,
    ]);
    addTearDown(() => client.kill(priority: Isolate.immediate));
    final iterator = StreamIterator(messages);
    expect(await iterator.moveNext(), isTrue);
    final command = iterator.current as SendPort;
    command.send(true);
    sleep(const Duration(seconds: 1));
    final resumed = DateTime.now().microsecondsSinceEpoch;
    expect(
      await iterator.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    final result = iterator.current as List;
    expect(result[0], HttpStatus.partialContent);
    expect(result[1], [0x66, 0x4c]);
    expect(result[2] as int, lessThan(resumed));
    await iterator.cancel();
  });

  test('无损音质使用精确时长和定位，普通音质不额外解析时间轴', () async {
    final root = await Directory.systemTemp.createTemp('isolated-precision-');
    addTearDown(() => root.delete(recursive: true));
    final cache = AudioCache(directory: () async => root);
    addTearDown(cache.dispose);

    final lossless = await cache.fileFor(['tx', 'song', 'flac']);
    await lossless.writeAsBytes([0x66, 0x4c, 0x61, 0x43]);
    final precise = await cache.isolatedSource(
      file: lossless,
      uri: Uri.parse('https://example.com/flac'),
      preferPreciseTiming: true,
    );
    expect(precise, isA<ProgressiveAudioSource>());
    expect(
      (precise as ProgressiveAudioSource)
          .options
          ?.darwinAssetOptions
          ?.preferPreciseDurationAndTiming,
      isTrue,
    );

    final standard = await cache.fileFor(['tx', 'song', '320k']);
    await standard.writeAsBytes([0xff, 0xfb, 0x90, 0x64]);
    final plain = await cache.isolatedSource(
      file: standard,
      uri: Uri.parse('https://example.com/mp3'),
    );
    expect(
      (plain as ProgressiveAudioSource).options?.darwinAssetOptions,
      isNull,
    );
  });

  test('隔离代理保留请求头、格式识别和完整音频缓存', () async {
    final oldOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = oldOverrides);
    final root = await Directory.systemTemp.createTemp('isolated-stream-');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bytes = [0x66, 0x4c, 0x61, 0x43, ...List<int>.filled(65532, 7)];
    server.listen((request) async {
      expect(request.headers.value('x-test'), 'header');
      request.response.headers.contentType = ContentType('audio', 'x-ogg');
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });
    final cache = AudioCache(directory: () async => root);
    addTearDown(cache.dispose);
    final file = await cache.fileFor(['tx', 'stream', 'flac']);
    final source = await cache.isolatedSource(
      file: file,
      uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
      headers: {'x-test': 'header'},
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.getUrl(source.uri);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
    final response = await request.close().timeout(const Duration(seconds: 5));
    expect(response.statusCode, HttpStatus.partialContent);
    expect(response.headers.contentType?.mimeType, 'audio/flac');
    expect(await response.expand((chunk) => chunk).toList(), [0x66, 0x4c]);
    for (var i = 0; i < 100 && !await file.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await file.readAsBytes(), bytes);
  });
}
