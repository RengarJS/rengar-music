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
    final source = LockCachingAudioSource(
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
