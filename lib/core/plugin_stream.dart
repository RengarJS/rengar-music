// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';

import 'plugin_runtime.dart';
import 'request_retry.dart';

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
    this.onClose,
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
  final FutureOr<void> Function()? onClose;
  final PluginCancellationToken _cancellation = PluginCancellationToken();
  final int batchSize;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  bool _cancelled = false;

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _cancellation.cancel();
    _client.close(force: true);
    final cleanup = onClose;
    if (cleanup != null) {
      unawaited(Future<void>.sync(cleanup));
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
    var offset = start;
    for (var attempt = 1; !_cancelled && offset < end; attempt++) {
      try {
        await for (final bytes in _readRange(offset, end)) {
          offset += bytes.length;
          yield bytes;
        }
        return;
      } catch (error) {
        if (_cancelled) return;
        if (attempt >= maxRequestAttempts || !isRequestFailure(error)) rethrow;
      }
    }
  }

  Stream<List<int>> _readRange(int start, int end) async* {
    final request = await _client.getUrl(uri);
    request.followRedirects = false;
    headers.forEach(request.headers.set);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${end - 1}');
    final response = await request.close().timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        request.abort();
        throw TimeoutException('音频范围请求超时');
      },
    );
    final range = response.headers.value(HttpHeaders.contentRangeHeader);
    if (response.statusCode != HttpStatus.partialContent ||
        range != 'bytes $start-${end - 1}/$length') {
      await response.listen(null).cancel();
      throw const HttpException('音源没有返回有效的音频范围');
    }
    if (_cancelled) return;
    var processed = 0;
    final pending = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      pending.add(chunk);
      // Deliver the header and first frames without waiting for a full batch.
      final target = switch (processed) {
        0 => min(batchSize, 8 * 1024),
        < 64 * 1024 => min(batchSize, 32 * 1024),
        _ => batchSize,
      };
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
      throw const HttpException('音频处理结果不完整');
    }
  }
}

/// Exposes transformed bytes to a URI source, which can enable precise timing
/// on AVFoundation (StreamAudioSource does not expose that option).
class PluginStreamServer {
  PluginStreamServer._(this.source, this._server);

  final LocalAudioStreamSource source;
  final HttpServer _server;
  _RangeCache? _cache;

  void cacheTo(File file) {
    _cache = _RangeCache(file, source.length, source.contentType);
  }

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

  // Windows cannot rename just_audio's open .part file. Use our range
  // server when the origin supports seeking, otherwise keep direct playback.
  static Future<PluginStreamServer?> tryDirect(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      final range = response.headers.value(HttpHeaders.contentRangeHeader);
      final match = RegExp(r'^bytes 0-0/([1-9]\d*)$').firstMatch(range ?? '');
      if (response.statusCode != 206 || match == null) return null;
      final mime = response.headers.contentType?.mimeType ?? 'audio/mpeg';
      if (mime.contains('mpegurl')) return null;
      return await start(
        PluginStream(
          uri: uri,
          headers: headers,
          length: int.parse(match[1]!),
          contentType: mime,
          transform: (_, bytes, _) async => bytes,
        ),
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<PluginStreamServer> start(LocalAudioStreamSource source) async {
    late final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (_) {
      source.cancel();
      rethrow;
    }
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
        final bytes = source.readRange(start, end);
        final cache = _cache;
        await response.addStream(
          cache == null ? bytes : cache.record(bytes, start),
        );
      }
    } catch (_) {
      // Abort a response whose upstream request or transform failed.
    } finally {
      await response.close().catchError((_) {});
    }
  }

  void close() {
    _cache?.close();
    source.cancel();
    _server.close(force: true);
  }
}

// Players can probe the tail and seek concurrently. File length alone cannot
// distinguish complete audio from a sparse file with gaps.
class _RangeCache {
  _RangeCache(this.file, this.length, this.mime);

  final File file;
  final int length;
  final String mime;
  late final part = File('${file.path}.${PluginStreamServer._token()}.part');
  RandomAccessFile? _handle;
  final _ranges = <(int, int)>[];
  Future<void> _pending = Future.value();
  bool _done = false;

  Stream<List<int>> record(Stream<List<int>> bytes, int offset) async* {
    await for (final chunk in bytes) {
      if (!_done) {
        _pending = _pending.then((_) => _write(offset, chunk));
        await _pending;
      }
      offset += chunk.length;
      yield chunk;
    }
  }

  Future<void> _write(int start, List<int> chunk) async {
    if (_done || chunk.isEmpty) return;
    var end = start + chunk.length;
    try {
      if (end > length) return await _discard();
      final handle = _handle ??= await part.open(mode: FileMode.write);
      await handle.setPosition(start);
      await handle.writeFrom(chunk);
      _ranges.removeWhere((range) {
        if (range.$2 < start || range.$1 > end) return false;
        start = min(start, range.$1);
        end = max(end, range.$2);
        return true;
      });
      _ranges.add((start, end));
      if (start != 0 || end != length) return;
      await handle.close();
      _handle = null;
      await File('${file.path}.mime').writeAsString(mime);
      await part.rename(file.path);
      _done = true;
    } on FileSystemException {
      await _discard();
    }
  }

  Future<void> _discard() async {
    _done = true;
    try {
      await _handle?.close();
      await part.delete();
    } on FileSystemException {
      // Clearing the cache can already have removed the directory.
    }
  }

  void close() {
    _pending = _pending.then((_) async {
      if (!_done) await _discard();
    });
  }
}
