import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/plugin_audio_transform.dart';
import 'package:rengar_music/core/plugin_stream.dart';

class _Transform implements PluginAudioTransform {
  _Transform(this.offset);
  int offset;
  @override
  Future<List<int>> transform(List<int> bytes) async => [
    for (final byte in bytes) byte ^ (offset++ & 255),
  ];
  @override
  Future<List<int>> finish() async => [];
  @override
  Future<void> close() async {}
}

void main() {
  test('larger batches preserve decoded bytes and seek offsets', () async {
    const length = 2 * 1024 * 1024 + 137;
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      final range = RegExp(r'bytes=(\d+)-(\d+)')
          .firstMatch(request.headers.value('range')!)!;
      final start = int.parse(range[1]!);
      final end = int.parse(range[2]!);
      request.response.statusCode = 206;
      request.response.headers.set(
        'content-range',
        'bytes $start-$end/$length',
      );
      request.response.add(
        List<int>.generate(end - start + 1, (index) => (start + index) & 255),
      );
      await request.response.close();
    });
    final source = PluginStream(
      uri: Uri.parse('http://127.0.0.1:${upstream.port}/audio'),
      headers: {},
      length: length,
      contentType: 'audio/flac',
      batchSize: 1024 * 1024,
      openTransform: (offset) async => _Transform(offset),
    );
    try {
      var count = 0;
      await for (final bytes in source.readRange(37, length)) {
        count += bytes.length;
        expect(bytes.every((byte) => byte == 0), isTrue);
      }
      expect(count, length - 37);
    } finally {
      source.cancel();
      await upstream.close(force: true);
    }
  });
  test(
    'cancelling while a range is opening completes without an error',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        request.response.statusCode = 206;
        request.response.headers.set('content-range', 'bytes 0-99/100');
        request.response.add(List.filled(100, 0));
        await request.response.close();
      });
      late final PluginStream source;
      source = PluginStream(
        uri: Uri.parse('http://127.0.0.1:${upstream.port}/audio'),
        headers: {},
        length: 100,
        contentType: 'audio/mpeg',
        openTransform: (offset) async {
          source.cancel();
          return _Transform(offset);
        },
      );
      try {
        expect(await source.readRange(0, 100).toList(), isEmpty);
      } finally {
        await upstream.close(force: true);
      }
    },
  );
  test(
    'local playback proxy serves transformed full and seek ranges',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final input = List<int>.generate(100, (i) => i);
      upstream.listen((request) async {
        final match = RegExp(r'bytes=(\d+)-(\d+)')
            .firstMatch(request.headers.value('range')!)!;
        final start = int.parse(match[1]!);
        final end = int.parse(match[2]!);
        request.response.statusCode = 206;
        request.response.headers.set('content-range', 'bytes $start-$end/100');
        request.response.add(input.sublist(start, end + 1));
        await request.response.close();
      });
      final source = PluginStream(
        uri: Uri.parse('http://127.0.0.1:${upstream.port}/audio'),
        headers: {},
        length: 100,
        contentType: 'audio/mpeg',
        openTransform: (offset) async => _Transform(offset),
      );
      final proxy = await PluginStreamServer.start(source);
      final client = HttpClient();
      try {
        Future<HttpClientResponse> get([String? range]) async {
          final request = await client.getUrl(proxy.uri);
          if (range != null) request.headers.set('range', range);
          return request.close();
        }

        final full = await get();
        expect(full.statusCode, 200);
        expect(full.contentLength, 100);
        expect(await full.expand((x) => x).toList(), List.filled(100, 0));
        final seek = await get('bytes=25-39');
        expect(seek.statusCode, 206);
        expect(seek.headers.value('content-range'), 'bytes 25-39/100');
        expect(await seek.expand((x) => x).toList(), List.filled(15, 0));
        final suffix = await get('bytes=-5');
        expect(suffix.headers.value('content-range'), 'bytes 95-99/100');
        expect(await suffix.expand((x) => x).toList(), List.filled(5, 0));
        final invalid = await get('bytes=100-');
        expect(invalid.statusCode, 416);
        await invalid.drain<void>();
      } finally {
        client.close(force: true);
        proxy.close();
        await upstream.close(force: true);
      }
    },
  );
  test(
    'transforms independent byte ranges using their actual offsets',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final input = List<int>.generate(100, (i) => i);
      server.listen((request) async {
        final range = RegExp(r'bytes=(\d+)-(\d+)')
            .firstMatch(request.headers.value('range')!)!;
        final start = int.parse(range[1]!);
        final end = int.parse(range[2]!);
        request.response.statusCode = 206;
        request.response.headers.set('content-range', 'bytes $start-$end/100');
        request.response.add(input.sublist(start, end + 1));
        await request.response.close();
      });
      try {
        final source = PluginStream(
          uri: Uri.parse('http://127.0.0.1:${server.port}/audio'),
          headers: {},
          length: 100,
          contentType: 'audio/mpeg',
          openTransform: (offset) async => _Transform(offset),
        );
        final first = await source.request(0, 10);
        final seek = await source.request(25, 40);
        expect(
          await first.stream.expand((x) => x).toList(),
          List.filled(10, 0),
        );
        expect(await seek.stream.expand((x) => x).toList(), List.filled(15, 0));
      } finally {
        await server.close(force: true);
      }
    },
  );
}
