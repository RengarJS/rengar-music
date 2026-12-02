// just_audio currently exposes streaming playback caching as experimental.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

/// The cache was cleared while an audio source was being prepared.
class AudioCacheInvalidated implements Exception {}

/// Some music servers label FLAC files as Ogg or generic binary data. Inspect
/// the container itself so the native player receives the correct MIME type.
class _FormatAwareCachingAudioSource extends LockCachingAudioSource {
  _FormatAwareCachingAudioSource(
    super.uri, {
    super.headers,
    super.cacheFile,
    super.tag,
  });

  Future<String?>? _format;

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
    if (_format == null && (start == null || start == 0)) {
      final detected = Completer<String?>();
      _format = detected.future;
      // The first request may fail before another request awaits this future.
      detected.future.ignore();
      StreamIterator<List<int>>? iterator;
      try {
        final shortRange = start == 0 && end != null && end < 12;
        final response = await super.request(start, shortRange ? 12 : end);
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
      final pendingRange = super.request(start, end);
      pendingRange.ignore();
      try {
        final beginning = await super.request(0, 12);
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
    final response = await super.request(start, end);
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
  AudioCache({Future<Directory> Function()? directory})
    : _directory = directory ?? getTemporaryDirectory;

  final Future<Directory> Function() _directory;
  Future<void>? _initializing;
  late Directory _root;
  late String _generation;
  final Map<String, LockCachingAudioSource> _active = {};
  final Set<String> _retired = {};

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
    await _initialize();
    final dir = Directory('${_root.path}/$_generation');
    await dir.create(recursive: true);
    return File('${dir.path}/${_key(identity)}');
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
    final source = _FormatAwareCachingAudioSource(
      uri,
      headers: headers,
      cacheFile: file,
      tag: tag,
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

  /// Forget a failed source so the next attempt can use a fresh address.
  void discard(AudioSource source) {
    _active.removeWhere((_, active) => identical(active, source));
  }

  Future<void> _releaseWhenComplete(
    File file,
    LockCachingAudioSource source,
  ) async {
    // just_audio can emit 100% before renaming its partial file. Do not
    // remove its directory while that final write is still in progress.
    for (var attempt = 0; attempt < 100; attempt++) {
      if (await file.exists()) {
        if (identical(_active[file.path], source)) _active.remove(file.path);
        await _cleanRetired();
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
      )) {
        continue;
      }
      final dir = Directory(path);
      if (await dir.exists()) await dir.delete(recursive: true);
      _retired.remove(generation);
    }
  }
}
