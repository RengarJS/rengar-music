// just_audio currently exposes streaming playback caching as experimental.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The cache was cleared while an audio source was being prepared.
class AudioCacheInvalidated implements Exception {}

class _IsolatedCacheEntry {
  _IsolatedCacheEntry(this.file, this.uri, this.headers)
    : source = _FormatAwareCachingAudioSource(
        uri,
        headers: headers,
        cacheFile: file,
      );

  final File file;
  final Uri uri;
  final Map<String, String>? headers;
  _FormatAwareCachingAudioSource source;
  StreamSubscription<double>? progress;
}

/// Serve iOS playback outside the Flutter UI isolate. AVPlayer may wait for
/// a local response while the main thread is synchronously querying it.
Future<void> _isolatedAudioProxy(SendPort owner) async {
  final commands = ReceivePort();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final entries = <String, _IsolatedCacheEntry>{};
  owner.send([commands.sendPort, server.port]);

  server.listen((request) async {
    final entry = entries[request.uri.pathSegments.firstOrNull];
    if (entry == null || request.method != 'GET') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final range = RegExp(r'^bytes=(\d+)-(\d*)$')
        .firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
    final start = range == null ? null : int.tryParse(range[1]!);
    final last = range == null || range[2]!.isEmpty
        ? null
        : int.tryParse(range[2]!);
    try {
      final response = await entry.source.request(
        start,
        last == null ? null : last + 1,
      );
      final out = request.response;
      out.headers.set(HttpHeaders.contentTypeHeader, response.contentType);
      if (response.rangeRequestsSupported) {
        out.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      }
      final offset = response.offset;
      final length = response.contentLength;
      if (offset != null && length != null && length > 0) {
        out.statusCode = HttpStatus.partialContent;
        out.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $offset-${offset + length - 1}/${response.sourceLength ?? '*'}',
        );
      }
      if (length != null) out.contentLength = length;
      await out.addStream(response.stream);
      await out.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  });

  commands.listen((message) {
    if (message == 'close') {
      commands.close();
      unawaited(server.close(force: true));
      return;
    }
    if (message is String) {
      // Existing HTTP responses keep their own references until they finish.
      unawaited(entries.remove(message)?.progress?.cancel());
      return;
    }
    final data = message as List;
    final token = data[0] as String;
    final reply = data[4] as SendPort;
    final entry = _IsolatedCacheEntry(
      File(data[1] as String),
      Uri.parse(data[2] as String),
      (data[3] as Map?)?.cast<String, String>(),
    );
    entries[token] = entry;
    entry.progress = entry.source.downloadProgressStream.listen((value) {
      if (value < 1) return;
      unawaited(entry.progress?.cancel());
      entry.progress = null;
      unawaited(() async {
        for (var attempt = 0; attempt < 100; attempt++) {
          if (!entries.containsKey(token)) return;
          if (await entry.file.exists()) {
            // Drop the streaming source and its buffers after the rename.
            entry.source = _FormatAwareCachingAudioSource(
              entry.uri,
              headers: entry.headers,
              cacheFile: entry.file,
            );
            owner.send(['complete', token, entry.file.path]);
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }());
    });
    reply.send(true);
  });
}

class _IsolatedAudioProxy {
  _IsolatedAudioProxy(this.isolate, this.events, this.commands, this.port);

  final Isolate isolate;
  final ReceivePort events;
  final SendPort commands;
  final int port;

  static Future<_IsolatedAudioProxy> start(
    void Function(String token, String path) onComplete,
  ) async {
    final events = ReceivePort();
    final ready = Completer<(SendPort, int)>();
    events.listen((message) {
      if (message is List && message.length == 2 && message[0] is SendPort) {
        ready.complete((message[0] as SendPort, message[1] as int));
      } else if (message is List &&
          message.length == 3 &&
          message[0] == 'complete') {
        onComplete(message[1] as String, message[2] as String);
      }
    });
    final isolate = await Isolate.spawn(_isolatedAudioProxy, events.sendPort);
    try {
      final (commands, port) = await ready.future.timeout(
        const Duration(seconds: 10),
      );
      return _IsolatedAudioProxy(isolate, events, commands, port);
    } catch (_) {
      isolate.kill(priority: Isolate.immediate);
      events.close();
      rethrow;
    }
  }

  Future<Uri> register({
    required String token,
    required File file,
    required Uri uri,
    Map<String, String>? headers,
  }) async {
    final reply = ReceivePort();
    try {
      commands.send([
        token,
        file.path,
        uri.toString(),
        headers,
        reply.sendPort,
      ]);
      await reply.first.timeout(const Duration(seconds: 10));
      return Uri.http('127.0.0.1:$port', '/$token');
    } finally {
      reply.close();
    }
  }

  void dispose() {
    isolate.kill(priority: Isolate.immediate);
    events.close();
  }
}

/// Some music servers label FLAC files as Ogg or generic binary data. Inspect
/// the container itself so the native player receives the correct MIME type.
class _FormatAwareCachingAudioSource extends LockCachingAudioSource {
  _FormatAwareCachingAudioSource(
    super.uri, {
    super.headers,
    super.cacheFile,
    super.tag,
    this.onIdle,
  });

  final void Function()? onIdle;
  int pendingRequests = 0;
  Future<String?>? _format;

  Future<StreamAudioResponse> _requestWithRenameRetry(
    int? start,
    int? end,
  ) async {
    try {
      return await super.request(start, end);
    } on PathNotFoundException catch (error) {
      // just_audio can rename the completed .part file between queuing a
      // response and opening it. Retry only when that completed cache exists.
      final completed = await cacheFile;
      if (error.path != '${completed.path}.part' || !await completed.exists()) {
        rethrow;
      }
      return super.request(start, end);
    }
  }

  String? _detectFormat(List<int> prefix) {
    bool startsWith(List<int> bytes, [int offset = 0]) =>
        prefix.length >= offset + bytes.length &&
        List.generate(
          bytes.length,
          (i) => prefix[offset + i] == bytes[i],
        ).every((match) => match);
    if (startsWith([0x66, 0x4c, 0x61, 0x43])) return 'audio/flac';
    if (startsWith([0x52, 0x49, 0x46, 0x46]) &&
        startsWith([0x57, 0x41, 0x56, 0x45], 8)) {
      return 'audio/wav';
    }
    if (startsWith([0x66, 0x74, 0x79, 0x70], 4)) return 'audio/mp4';
    if (startsWith([0x4f, 0x67, 0x67, 0x53])) return 'audio/ogg';
    return null;
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    pendingRequests++;
    try {
      late StreamAudioResponse response;
      try {
        response = await _request(start, end);
      } on PathNotFoundException catch (error) {
        final completed = await cacheFile;
        if (error.path != '${completed.path}.part' ||
            !await completed.exists()) {
          rethrow;
        }
        // Opening the buffered response can race with the same rename even
        // after super.request has already returned.
        _format = null;
        response = await _request(start, end);
      }
      response = _serveCachedRange(response, start, end);
      Stream<List<int>> tracked() async* {
        try {
          yield* response.stream;
        } finally {
          pendingRequests--;
          if (pendingRequests == 0) onIdle?.call();
        }
      }

      return _withFormat(response, null, tracked());
    } catch (_) {
      pendingRequests--;
      if (pendingRequests == 0) onIdle?.call();
      rethrow;
    }
  }

  // LockCachingAudioSource treats an absent Accept-Ranges header as proof
  // that ranges are unsupported. Some servers still implement Range correctly.
  // Its in-progress cache supplies the whole response in that case, so expose
  // a range by slicing that stream when the full length is known.
  StreamAudioResponse _serveCachedRange(
    StreamAudioResponse response,
    int? start,
    int? end,
  ) {
    final length = response.contentLength;
    if (response.rangeRequestsSupported ||
        response.offset != null ||
        length == null ||
        length <= 0) {
      return response;
    }
    if (start == null) {
      return StreamAudioResponse(
        rangeRequestsSupported: true,
        sourceLength: null,
        contentLength: length,
        offset: null,
        stream: response.stream,
        contentType: response.contentType,
      );
    }
    if (start >= length) return response;
    final stop = min(end ?? length, length);
    Stream<List<int>> slice() async* {
      var offset = 0;
      await for (final chunk in response.stream) {
        final next = offset + chunk.length;
        if (next > start && offset < stop) {
          yield chunk.sublist(
            max(0, start - offset),
            min(chunk.length, stop - offset),
          );
        }
        offset = next;
        if (offset >= stop) break;
      }
    }

    return StreamAudioResponse(
      rangeRequestsSupported: true,
      sourceLength: length,
      contentLength: max(0, stop - start),
      offset: start,
      stream: slice(),
      contentType: response.contentType,
    );
  }

  Future<StreamAudioResponse> _request(int? start, int? end) async {
    if (_format == null && (start == null || start == 0)) {
      final detected = Completer<String?>();
      _format = detected.future;
      // The first request may fail before another request awaits this future.
      detected.future.ignore();
      StreamIterator<List<int>>? iterator;
      try {
        final shortRange = start == 0 && end != null && end < 12;
        final response = await _requestWithRenameRetry(
          start,
          shortRange ? 12 : end,
        );
        iterator = StreamIterator(response.stream);
        final chunks = <List<int>>[];
        final prefix = <int>[];
        while (prefix.length < 12 && await iterator.moveNext()) {
          final chunk = iterator.current;
          chunks.add(chunk);
          prefix.addAll(chunk.take(12 - prefix.length));
        }
        final format = _detectFormat(prefix);
        detected.complete(format);
        if (shortRange && response.offset == 0) {
          // The cache only wakes queued requests when another network chunk
          // arrives. Serve the initial two-byte iOS probe from the bytes we
          // just read instead of queuing a second request behind the download.
          await iterator.cancel();
          final bytes = prefix.take(end).toList();
          return StreamAudioResponse(
            rangeRequestsSupported: response.rangeRequestsSupported,
            sourceLength: response.sourceLength,
            contentLength: bytes.length,
            offset: 0,
            stream: Stream.value(bytes),
            contentType: format ?? response.contentType,
          );
        }
        final input = iterator;
        Stream<List<int>> replay() async* {
          try {
            yield* Stream.fromIterable(chunks);
            while (await input.moveNext()) {
              yield input.current;
            }
          } finally {
            await input.cancel();
          }
        }

        return _withFormat(response, format, replay());
      } catch (error, stack) {
        await iterator?.cancel();
        if (!detected.isCompleted) detected.completeError(error, stack);
        rethrow;
      }
    }
    if (_format == null) {
      // Queue a later initial range alongside the prefix request. Waiting to
      // queue it until after the prefix can leave it stuck until another chunk
      // arrives, even when the requested bytes are already cached.
      final detected = Completer<String?>();
      _format = detected.future;
      detected.future.ignore();
      final pendingRange = _requestWithRenameRetry(start, end);
      pendingRange.ignore();
      try {
        final beginning = await _requestWithRenameRetry(0, 12);
        final iterator = StreamIterator(beginning.stream);
        final bytes = <int>[];
        try {
          while (bytes.length < 12 && await iterator.moveNext()) {
            bytes.addAll(iterator.current.take(12 - bytes.length));
          }
        } finally {
          await iterator.cancel();
        }
        final format = _detectFormat(bytes);
        detected.complete(format);
        final response = await pendingRange;
        return _withFormat(response, format, response.stream);
      } catch (error, stack) {
        if (!detected.isCompleted) detected.completeError(error, stack);
        rethrow;
      }
    }
    final format = await _format;
    final response = await _requestWithRenameRetry(start, end);
    return _withFormat(response, format, response.stream);
  }

  StreamAudioResponse _withFormat(
    StreamAudioResponse response,
    String? format,
    Stream<List<int>> stream,
  ) {
    return StreamAudioResponse(
      rangeRequestsSupported: response.rangeRequestsSupported,
      sourceLength: response.sourceLength,
      contentLength: response.contentLength,
      offset: response.offset,
      stream: stream,
      contentType: format ?? response.contentType,
    );
  }
}

/// Disposable playback cache, kept separately from the user's downloads.
class AudioCache {
  AudioCache({Future<Directory> Function()? directory, int? maxBytes})
    : _directory = directory ?? getTemporaryDirectory,
      _maxBytes = maxBytes ?? defaultMaxBytes,
      _customLimit = maxBytes != null;

  static const preferenceKey = 'audio_cache_limit_mb';
  static const bytesPerMegabyte = 1024 * 1024;
  static const minimumMegabytes = 500;
  static const defaultMaxBytes = 1024 * bytesPerMegabyte;
  final Future<Directory> Function() _directory;
  final bool _customLimit;
  int _maxBytes;
  int get maxBytes => _maxBytes;
  Future<void>? _settingsLoading;
  String? _currentPath;
  Future<void> _pruning = Future.value();
  Future<void>? _initializing;
  late Directory _root;
  late String _generation;
  final Map<String, LockCachingAudioSource> _active = {};
  final Map<String, ({String token, UriAudioSource source})> _darwinActive = {};
  final Map<String, Future<UriAudioSource>> _darwinPending = {};
  final Map<UriAudioSource, String> _proxyTokens = {};
  Future<_IsolatedAudioProxy>? _darwinProxy;
  bool _disposed = false;
  final Set<String> _retired = {};

  static bool validLimit(String? value) {
    final mb = value == null ? null : int.tryParse(value);
    return mb != null &&
        mb >= minimumMegabytes &&
        mb <= 9007199254740991 ~/ bytesPerMegabyte;
  }

  Future<void> loadLimit() {
    if (_customLimit) return Future.value();
    return _settingsLoading ??= () async {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(preferenceKey);
      _maxBytes = validLimit(value)
          ? int.parse(value!) * bytesPerMegabyte
          : defaultMaxBytes;
    }();
  }

  Future<void> setLimitMegabytes(int megabytes) async {
    if (!validLimit('$megabytes')) throw ArgumentError.value(megabytes);
    await loadLimit();
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(preferenceKey, '$megabytes')) {
      throw StateError('保存缓存上限失败');
    }
    _maxBytes = megabytes * bytesPerMegabyte;
    await _pruneIfAvailable();
  }

  Future<void> _pruneIfAvailable() async {
    try {
      await _initialize();
      await _prune();
    } on FileSystemException {
      // Keep the preference even when the temporary directory is unavailable.
    }
  }

  Future<void> _initialize() => _initializing ??= () async {
    _root = Directory('${(await _directory()).path}/audio_cache');
    await _root.create(recursive: true);
    final marker = File('${_root.path}/generation');
    _generation = await marker.exists()
        ? (await marker.readAsString()).trim()
        : '';
    if (!RegExp(r'^\d+$').hasMatch(_generation)) {
      _generation = DateTime.now().microsecondsSinceEpoch.toString();
      await marker.writeAsString(_generation, flush: true);
    }
    // Retired generations may remain after an app was closed while caching.
    await for (final entry in _root.list()) {
      if (entry is Directory &&
          entry.path.split(Platform.pathSeparator).last != _generation) {
        try {
          await entry.delete(recursive: true);
        } catch (_) {}
      }
    }
  }();

  String _key(List<Object?> identity) =>
      sha256.convert(utf8.encode(jsonEncode(identity))).toString();

  Future<File> fileFor(List<Object?> identity) async {
    await loadLimit();
    await _initialize();
    final dir = Directory('${_root.path}/$_generation');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${_key(identity)}');
    _currentPath = file.path;
    if (await file.exists()) {
      await file.setLastModified(DateTime.now());
    }
    await _prune();
    return file;
  }

  Future<int> usedBytes() async {
    await _initialize();
    final dir = Directory('${_root.path}/$_generation');
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is File) total += (await entry.stat()).size;
    }
    return total;
  }

  Future<void> _prune() {
    final task = _pruning.then((_) => _pruneFiles());
    _pruning = task.catchError((Object _) {});
    return task;
  }

  Future<void> _pruneFiles() async {
    final dir = Directory('${_root.path}/$_generation');
    if (!await dir.exists()) return;
    final groups = <String, List<(File, FileStat)>>{};
    var total = 0;
    await for (final entry in dir.list()) {
      if (entry is! File) continue;
      final name = entry.path.split(Platform.pathSeparator).last;
      final match = RegExp(
        r'^([a-f0-9]{64})(?:(?:\.[a-f0-9]{32})?\.part|\.mime)?$',
      ).firstMatch(name);
      if (match == null) continue;
      try {
        final stat = await entry.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        total += stat.size;
        (groups['${dir.path}/${match[1]}'] ??= []).add((entry, stat));
      } on FileSystemException {
        // Files can disappear if the system or the user clears the cache.
      }
    }
    final entries = groups.entries.toList()
      ..sort((a, b) {
        DateTime lastModified(List<(File, FileStat)> files) => files
            .map((entry) => entry.$2.modified)
            .reduce((a, b) => a.isAfter(b) ? a : b);
        return lastModified(a.value).compareTo(lastModified(b.value));
      });
    for (final entry in entries) {
      if (total <= maxBytes) break;
      if (entry.key == _currentPath ||
          _active.containsKey(entry.key) ||
          _darwinActive.containsKey(entry.key) ||
          _darwinPending.containsKey(entry.key)) {
        continue;
      }
      for (final (file, stat) in entry.value) {
        try {
          await file.delete();
          total -= stat.size;
        } on FileSystemException {
          // A file in use or removed concurrently can be retried later.
        }
      }
    }
  }

  Future<LockCachingAudioSource> source({
    required File file,
    required Uri uri,
    Map<String, String>? headers,
    Object? tag,
  }) async {
    await _initialize();
    if (file.parent.path != '${_root.path}/$_generation') {
      throw AudioCacheInvalidated();
    }
    final existing = _active[file.path];
    if (existing != null) return existing;
    late final _FormatAwareCachingAudioSource source;
    source = _FormatAwareCachingAudioSource(
      uri,
      headers: headers,
      cacheFile: file,
      tag: tag,
      onIdle: () {
        unawaited(_releaseWhenComplete(file, source).catchError((Object _) {}));
      },
    );
    _active[file.path] = source;
    late StreamSubscription<double> subscription;
    subscription = source.downloadProgressStream.listen((progress) {
      if (progress < 1) return;
      unawaited(subscription.cancel());
      unawaited(_releaseWhenComplete(file, source).catchError((Object _) {}));
    });
    return source;
  }

  /// The iOS and macOS native players must not depend on a proxy on Flutter's UI thread.
  ///
  /// Lossless/VBR sources such as FLAC need AVFoundation's precise duration and
  /// timing option. Without it the reported timeline is approximate and the
  /// progress bar/lyrics drift away from the audio actually being heard.
  Future<UriAudioSource> isolatedSource({
    required File file,
    required Uri uri,
    Map<String, String>? headers,
    Object? tag,
    bool preferPreciseTiming = false,
  }) async {
    await _initialize();
    if (_disposed || file.parent.path != '${_root.path}/$_generation') {
      throw AudioCacheInvalidated();
    }
    final existing = _darwinActive[file.path];
    if (existing != null) return existing.source;
    final pending = _darwinPending[file.path];
    if (pending != null) return pending;
    final request = () async {
      final proxy = await (_darwinProxy ??= _IsolatedAudioProxy.start((
        token,
        path,
      ) {
        final active = _darwinActive[path];
        if (active?.token == token) {
          _darwinActive.remove(path);
          unawaited(_cleanRetired().catchError((Object _) {}));
          unawaited(_prune().catchError((Object _) {}));
        }
      }));
      if (_disposed || file.parent.path != '${_root.path}/$_generation') {
        throw AudioCacheInvalidated();
      }
      final random = Random.secure();
      final token = List.generate(
        32,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final local = await proxy.register(
        token: token,
        file: file,
        uri: uri,
        headers: headers,
      );
      if (_disposed || file.parent.path != '${_root.path}/$_generation') {
        proxy.commands.send(token);
        throw AudioCacheInvalidated();
      }
      final source = preferPreciseTiming
          ? ProgressiveAudioSource(
              local,
              tag: tag,
              options: const ProgressiveAudioSourceOptions(
                darwinAssetOptions: DarwinAssetOptions(
                  preferPreciseDurationAndTiming: true,
                ),
              ),
            )
          : AudioSource.uri(local, tag: tag);
      _proxyTokens[source] = token;
      _darwinActive[file.path] = (token: token, source: source);
      // A complete cache can report completion before registration's reply is
      // delivered to this isolate.
      if (await file.exists()) _darwinActive.remove(file.path);
      return source;
    }();
    _darwinPending[file.path] = request;
    try {
      return await request;
    } finally {
      _darwinPending.remove(file.path);
      if (_retired.isNotEmpty) {
        unawaited(_cleanRetired().catchError((Object _) {}));
      }
    }
  }

  // Only retire old URLs once the new source has loaded. AVPlayer may still
  // issue range requests after a download reaches 100%.
  void retainPlaybackSource(AudioSource? current) {
    // A skipped track can still be writing its .part file. Reuse that
    // writer if the user goes back before the download finishes.
    final downloading = _darwinActive.values.map((item) => item.token).toSet();
    for (final source in _proxyTokens.keys.toList()) {
      if (!identical(source, current) &&
          !downloading.contains(_proxyTokens[source])) {
        discard(source);
      }
    }
  }

  /// Forget a failed source so the next attempt can use a fresh address.
  void discard(AudioSource source) {
    final token = _proxyTokens.remove(source);
    if (token != null) {
      unawaited(_darwinProxy!.then((proxy) => proxy.commands.send(token)));
    }
    _active.removeWhere((_, active) => identical(active, source));
    _darwinActive.removeWhere((_, active) => identical(active.source, source));
  }

  Future<void> _releaseWhenComplete(
    File file,
    _FormatAwareCachingAudioSource source,
  ) async {
    // just_audio can emit 100% before renaming its partial file. Do not
    // remove its directory while that final write is still in progress.
    for (var attempt = 0; attempt < 100; attempt++) {
      if (await file.exists()) {
        if (source.pendingRequests > 0) return;
        if (identical(_active[file.path], source)) _active.remove(file.path);
        await _cleanRetired();
        await _prune();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> clear() async {
    await _initialize();
    final previous = _generation;
    var next = DateTime.now().microsecondsSinceEpoch;
    if ('$next' == previous) next++;
    // Publish the new generation before retiring the old one. An in-flight
    // stream can finish without repopulating the cache visible to new plays.
    await File('${_root.path}/generation').writeAsString('$next', flush: true);
    _generation = '$next';
    _retired.add(previous);
    await _cleanRetired();
  }

  Future<void> _cleanRetired() async {
    for (final generation in _retired.toList()) {
      final path = '${_root.path}/$generation';
      if (_active.keys.any(
            (key) => key.startsWith('$path${Platform.pathSeparator}'),
          ) ||
          _darwinActive.keys.any(
            (key) => key.startsWith('$path${Platform.pathSeparator}'),
          ) ||
          _darwinPending.keys.any(
            (key) => key.startsWith('$path${Platform.pathSeparator}'),
          )) {
        continue;
      }
      final dir = Directory(path);
      if (await dir.exists()) await dir.delete(recursive: true);
      _retired.remove(generation);
    }
  }

  void dispose() {
    _disposed = true;
    final proxy = _darwinProxy;
    if (proxy != null) {
      unawaited(
        proxy.then((value) => value.dispose()).catchError((Object _) {}),
      );
    }
  }
}
