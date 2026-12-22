// ignore_for_file: experimental_member_use

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';

import 'plugin_runtime.dart';

typedef PluginTransform = Future<List<int>> Function(
  int offset,
  List<int> bytes,
  PluginCancellationToken cancellation,
);

/// Common random-access stream interface served by [PluginStreamServer].
abstract interface class LocalAudioStreamSource {
  int get length;
  String get contentType;
  Stream<List<int>> readRange(int start, int end);
  void cancel();
}

/// A length-preserving, randomly addressable plugin stream; never caches audio.
class PluginStream extends StreamAudioSource implements LocalAudioStreamSource {
  PluginStream({
    required this.uri,
    required this.headers,
    required this.length,
    required this.contentType,
    required this.transform,
    this.batchSize = 256 * 1024,
    super.tag,
  }) : assert(batchSize > 0);

  final Uri uri;
  final Map<String, String> headers;
  @override
  final int length;
  @override
  final String contentType;
  final PluginTransform transform;
  final PluginCancellationToken _cancellation = PluginCancellationToken();
  final int batchSize;
  final Set<HttpClient> _clients = {};
  bool _cancelled = false;

  @override
  void cancel() {
    _cancelled = true;
    _cancellation.cancel();
    final clients = _clients.toList();
    _clients.clear();
    for (final client in clients) {
      client.close(force: true);
    }
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final first = start ?? 0;
    final last = min(end ?? length, length);
    if (first < 0 || first >= length || last <= first) {
      throw RangeError('无效的音频范围');
    }
    return StreamAudioResponse(
      sourceLength: length,
      contentLength: last - first,
      offset: first,
      contentType: contentType,
      stream: readRange(first, last),
    );
  }

  @override
  Stream<List<int>> readRange(int start, int end) async* {
    if (_cancelled) return;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _clients.add(client);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${end - 1}');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final range = response.headers.value(HttpHeaders.contentRangeHeader);
      if (response.statusCode != HttpStatus.partialContent ||
          range != 'bytes $start-${end - 1}/$length') {
        throw const FormatException('音源没有返回有效的音频范围');
      }
      if (_cancelled) return;
      var processed = 0;
      final pending = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        pending.add(chunk);
        // Deliver the header and first frames without waiting for a full batch.
        final target = processed == 0 ? min(batchSize, 32 * 1024) : batchSize;
        if (pending.length < target) continue;
        final input = pending.takeBytes();
        final bytes = await transform(start + processed, input, _cancellation);
        if (_cancelled) return;
        if (bytes.length != input.length) {
          throw const FormatException('音频处理器改变了数据长度');
        }
        processed += bytes.length;
        if (processed > end - start) throw const FormatException('音频数据过长');
        yield bytes;
      }
      if (pending.isNotEmpty) {
        final input = pending.takeBytes();
        final bytes = await transform(start + processed, input, _cancellation);
        if (_cancelled) return;
        if (bytes.length != input.length) {
          throw const FormatException('音频处理器改变了数据长度');
        }
        processed += bytes.length;
        if (processed > end - start) throw const FormatException('音频数据过长');
        yield bytes;
      }
      if (processed != end - start) {
        throw const FormatException('音频处理结果不完整');
      }
    } catch (_) {
      if (!_cancelled) rethrow;
    } finally {
      client.close(force: true);
      _clients.remove(client);
    }
  }
}

/// Exposes transformed bytes to a URI source, which can enable precise timing
/// on AVFoundation (StreamAudioSource does not expose that option).
class PluginStreamServer {
  PluginStreamServer._(this.source, this._server);

  final LocalAudioStreamSource source;
  final HttpServer _server;
  late final Uri uri = Uri.http(
    '127.0.0.1:${_server.port}',
    '/${_token()}/audio',
  );

  static String _token() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static Future<PluginStreamServer> start(LocalAudioStreamSource source) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = PluginStreamServer._(source, server);
    server.listen(proxy._handle);
    return proxy;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.uri.path != uri.path ||
          (request.method != 'GET' && request.method != 'HEAD')) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final header = request.headers.value(HttpHeaders.rangeHeader);
      var start = 0;
      var end = source.length;
      if (header != null) {
        final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header);
        if (match == null || (match[1]!.isEmpty && match[2]!.isEmpty)) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */${source.length}',
          );
          return;
        }
        if (match[1]!.isEmpty) {
          final suffix = int.parse(match[2]!);
          start = max(0, source.length - suffix);
        } else {
          start = int.parse(match[1]!);
          if (match[2]!.isNotEmpty) {
            end = min(source.length, int.parse(match[2]!) + 1);
          }
        }
        if (start >= source.length || start >= end) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */${source.length}',
          );
          return;
        }
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${end - 1}/${source.length}',
        );
      }
      response.bufferOutput = false;
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.headers.set(HttpHeaders.contentTypeHeader, source.contentType);
      response.contentLength = end - start;
      if (request.method == 'GET') {
        await response.addStream(source.readRange(start, end));
      }
    } catch (_) {
      // Abort a response whose upstream request or transform failed.
    } finally {
      await response.close().catchError((_) {});
    }
  }

  void close() {
    source.cancel();
    _server.close(force: true);
  }
}
