import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/plugin_stream.dart';

Future<List<int>> _transform(
  int offset,
  List<int> bytes,
  Object cancellation,
) async => [for (final byte in bytes) byte ^ (offset++ & 255)];

void main() {
  for (final start in [0, 37]) {
    test(
      'range $start emits its first bytes before the next batch arrives',
      () async {
        const length = 512 * 1024;
        const firstSize = 8 * 1024;
        final release = Completer<void>();
        final first = Completer<List<int>>();
        final second = Completer<List<int>>();
        const secondSize = 32 * 1024;
        final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        upstream.listen((request) async {
          final response = request.response;
          response.statusCode = 206;
          response.headers.set(
            'content-range',
            'bytes $start-${length - 1}/$length',
          );
          response.contentLength = length - start;
          response.bufferOutput = false;
          response.add(List.filled(firstSize, 1));
          await response.flush();
          await Future.any([first.future, release.future]);
          response.add(List.filled(secondSize, 2));
          await response.flush();
          await release.future;
          response.add(List.filled(length - start - firstSize - secondSize, 2));
          await response.close();
        });
        final source = PluginStream(
          uri: Uri.parse('http://127.0.0.1:${upstream.port}/audio'),
          headers: {},
          length: length,
          contentType: 'audio/flac',
          transform: (offset, bytes, cancellation) async => bytes,
        );
        final output = source.readRange(start, length).expand((bytes) {
          if (!first.isCompleted) {
            first.complete(bytes);
          } else if (!second.isCompleted) {
            second.complete(bytes);
          }
          return bytes;
        }).toList();
        try {
          expect(
            await first.future.timeout(const Duration(seconds: 2)),
            List.filled(firstSize, 1),
          );
          expect(
            await second.future.timeout(const Duration(seconds: 2)),
            List.filled(secondSize, 2),
          );
        } finally {
          release.complete();
          try {
            expect(await output, [
              ...List.filled(firstSize, 1),
              ...List.filled(length - start - firstSize, 2),
            ]);
          } finally {
            source.cancel();
            await upstream.close(force: true);
          }
        }
      },
    );
  }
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
      transform: _transform,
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
        transform: (offset, bytes, cancellation) async {
          source.cancel();
          return _transform(offset, bytes, cancellation);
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
        transform: _transform,
      );
      final proxy = await PluginStreamServer.start(source);
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/audio');
      proxy.cacheTo(file);
      final client = HttpClient();
      try {
        Future<HttpClientResponse> get([String? range]) async {
          final request = await client.getUrl(proxy.uri);
          if (range != null) request.headers.set('range', range);
          return request.close();
        }

        await (await get('bytes=50-')).drain<void>();
        expect(await file.exists(), isFalse);
        await (await get('bytes=0-24')).drain<void>();
        expect(await file.exists(), isFalse);
        await (await get('bytes=20-55')).drain<void>();
        expect(await file.readAsBytes(), List.filled(100, 0));
        expect(await File('${file.path}.mime').readAsString(), 'audio/mpeg');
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
        final direct = await PluginStreamServer.tryDirect(source.uri, {});
        expect(direct, isNotNull);
        try {
          final raw = await (await client.getUrl(direct!.uri)).close();
          expect(await raw.expand((x) => x).toList(), input);
        } finally {
          direct?.close();
        }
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
      final ports = <int>{};
      server.listen((request) async {
        ports.add(request.connectionInfo!.remotePort);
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
          transform: _transform,
        );
        addTearDown(source.cancel);
        final first = await source.request(0, 10);
        final seek = await source.request(25, 40);
        expect(
          await first.stream.expand((x) => x).toList(),
          List.filled(10, 0),
        );
        expect(await seek.stream.expand((x) => x).toList(), List.filled(15, 0));
        expect(ports, hasLength(1));
      } finally {
        await server.close(force: true);
      }
    },
  );
}
