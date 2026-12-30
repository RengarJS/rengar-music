import 'package:rengar_music/core/app_errors.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';

import 'plugin_runtime.dart';
import 'request_retry.dart';

enum DownloadStatus { downloading, completed, failed, missing }

String _safeFilePart(String value, String fallback, {int maxBytes = 60}) {
  final cleaned = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f-\x9f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final result = StringBuffer();
  var size = 0;
  for (final rune in cleaned.runes) {
    final character = String.fromCharCode(rune);
    final length = utf8.encode(character).length;
    if (size + length > maxBytes) break;
    result.write(character);
    size += length;
  }
  final part = result.toString().replaceAll(RegExp(r'[. ]+$'), '');
  return part.isEmpty ? fallback : part;
}

String _songFileStem(DownloadTask task) {
  final platform = task.song.source;
  return '${_safeFilePart(task.song.artist, '未知歌手')} - '
      '${_safeFilePart(task.song.title, '未知歌曲')} - '
      '${_safeFilePart(platform, '未知平台', maxBytes: 20)} - '
      '${_safeFilePart(task.quality?.toUpperCase() ?? '', '默认音质', maxBytes: 20)}';
}

String _taskFileStem(DownloadTask task) {
  final name = task.fileName;
  return name == null ? task.id : name.substring(0, name.lastIndexOf('.'));
}

bool _validTaskFileName(DownloadTask task, String name) {
  final stem = RegExp.escape(_songFileStem(task));
  return RegExp('^$stem(?: \\((?:[2-9]|[1-9][0-9]+)\\))?\\.[a-z0-9]+\$')
      .hasMatch(name);
}

class DownloadTask {
  DownloadTask({required this.id, required this.song, required this.quality});
  final String id;
  final Song song;
  final String? quality;
  DownloadStatus status = DownloadStatus.downloading;
  int received = 0;
  int? total;
  String? fileName;
  String? directory;
  bool? hasCover;
  bool? hasLyrics;
  String? error;

  Map<String, dynamic> toJson() => {
    'id': id,
    'song':
        (LocalPlaylist(id: '', name: '', songs: [song]).toJson()['songs']
                as List)
            .single,
    'quality': quality,
    'status': status.name,
    'received': received,
    'total': total,
    'fileName': fileName,
    'directory': directory,
    'hasCover': hasCover,
    'hasLyrics': hasLyrics,
    'error': error,
  };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final song = LocalPlaylist.fromJson({
      'id': '',
      'name': '',
      'songs': [json['song']],
    }).songs.single;
    final task = DownloadTask(
      id: json['id'] as String,
      song: song,
      quality: json['quality'] as String?,
    );
    task.status =
        DownloadStatus.values
            .where((s) => s.name == json['status'])
            .firstOrNull ??
        DownloadStatus.failed;
    task.received = (json['received'] as num?)?.toInt() ?? 0;
    task.total = (json['total'] as num?)?.toInt();
    task.fileName = json['fileName'] as String?;
    task.directory = json['directory'] as String?;
    task.hasCover = json['hasCover'] as bool?;
    task.hasLyrics = json['hasLyrics'] as bool?;
    task.error = json['error'] as String?;
    return task;
  }
}

class DownloadAddress {
  const DownloadAddress(this.url, [this.headers = const {}, this.close]);
  final String url;
  final Map<String, String> headers;
  final void Function()? close;
}

typedef DownloadResolver = Future<DownloadAddress> Function(
  Song song,
  String? quality,
  PluginCancellationToken cancellation,
);
typedef DownloadLyricsResolver = Future<Map<String, dynamic>?> Function(
  Song song,
);

class DownloadDirectoryUnavailable implements Exception {
  const DownloadDirectoryUnavailable();
}

class DownloadManager extends ChangeNotifier {
  DownloadManager({
    required this.storage,
    required this.resolve,
    this.resolveLyrics,
    Future<Directory> Function()? directory,
    @visibleForTesting this.androidPublicStorage,
  }) : _directory = directory ?? _defaultDownloadRoot,
       _systemStorage = directory == null;

  static const _storageChannel = MethodChannel('rengar_music/download_storage');

  static Future<Directory> _defaultDownloadRoot() async {
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      final downloads = await getDownloadsDirectory();
      if (downloads == null) throw StateError('无法找到系统下载目录');
      return downloads;
    }
    if (Platform.isIOS) return getApplicationSupportDirectory();
    if (Platform.isAndroid) return getTemporaryDirectory();
    throw UnsupportedError('不支持的下载平台');
  }

  Future<String> _defaultLocation() async {
    if (Platform.isMacOS || Platform.isWindows) {
      final path = await _storageChannel.invokeMethod<String>('musicDirectory');
      if (path == null || path.isEmpty) throw StateError('无法找到系统音乐目录');
      return '${Directory(path).path}${Platform.pathSeparator}RengarMusic';
    }
    final root = await _directory();
    return '${root.path}${Platform.pathSeparator}RengarMusic';
  }

  final MusicStorage storage;
  final DownloadResolver resolve;
  final DownloadLyricsResolver? resolveLyrics;
  final Future<Directory> Function() _directory;
  final bool _systemStorage;
  @visibleForTesting
  final bool? androidPublicStorage;
  int _readSequence = 0;
  bool get _androidPublic =>
      androidPublicStorage ?? (_systemStorage && Platform.isAndroid);
  final List<DownloadTask> _tasks = [];
  final _resolving = <String, PluginCancellationToken>{};
  final Map<String, HttpClient> _clients = {};
  Future<void> _nameReservation = Future.value();
  final Map<String, String> _pendingNames = {};
  Future<void>? _loading;
  bool _disposed = false;
  bool _readable = true;
  String? _selectedDirectory;
  String? get selectedDirectory => _selectedDirectory;
  bool get canChangeDirectory => _systemStorage && !Platform.isIOS;
  bool get hasActiveDownloads =>
      _tasks.any((task) => task.status == DownloadStatus.downloading);
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  Future<String> directoryLabel() async {
    await load();
    if (_selectedDirectory != null) {
      if (Platform.isAndroid) {
        final uri = Uri.tryParse(_selectedDirectory!);
        if (uri != null && uri.pathSegments.isNotEmpty) {
          return uri.pathSegments.last;
        }
      }
      return _selectedDirectory!;
    }
    if (Platform.isAndroid) return '下载/RengarMusic';
    return _defaultLocation();
  }

  Future<void> openDirectory() async {
    await load();
    if (!_readable) throw StateError('无法读取下载记录');

    if (Platform.isAndroid) {
      await _storageChannel.invokeMethod<void>('openDirectory', {
        'directory': _selectedDirectory,
      });
      return;
    }

    final path = _selectedDirectory ?? await _defaultLocation();
    final directory = Directory(path);
    if (!await directory.exists()) {
      if (_selectedDirectory != null) throw StateError('下载目录不存在');
      await directory.create(recursive: true);
    }

    if (Platform.isMacOS) {
      await _storageChannel.invokeMethod<void>('openDirectory', {
        'directory': path,
      });
      return;
    }
    if (Platform.isWindows || Platform.isLinux) {
      await Process.start(Platform.isWindows ? 'explorer.exe' : 'xdg-open', [
        directory.path,
      ], mode: ProcessStartMode.detached);
      return;
    }
    throw UnsupportedError('当前平台不支持打开下载目录');
  }

  Future<bool> chooseDirectory() async {
    await load();
    if (!_readable) throw StateError('无法读取下载记录');
    if (!canChangeDirectory || hasActiveDownloads) return false;
    final String? selected;
    if (Platform.isAndroid || Platform.isMacOS) {
      selected = await _storageChannel.invokeMethod<String>('chooseDirectory');
    } else {
      final uri = await FilePicker.pickDirectory(dialogTitle: '选择下载目录');
      selected = uri?.toFilePath();
    }
    if (selected == null || hasActiveDownloads) return false;
    final previous = _selectedDirectory;
    _selectedDirectory = selected;
    try {
      await _save();
    } catch (_) {
      _selectedDirectory = previous;
      rethrow;
    }
    notifyListeners();
    return true;
  }

  Future<void> resetDirectory() async {
    await load();
    if (!_readable) throw StateError('无法读取下载记录');
    if (!canChangeDirectory || hasActiveDownloads) return;
    final previous = _selectedDirectory;
    _selectedDirectory = null;
    try {
      await _save();
    } catch (_) {
      _selectedDirectory = previous;
      rethrow;
    }
    notifyListeners();
  }

  Future<bool> ensureAccess([String? directory]) async {
    if (!_systemStorage) return true;
    if (Platform.isAndroid) {
      return await _storageChannel.invokeMethod<bool>('ensureAccess', {
            'directory': directory,
          }) ??
          false;
    }
    return true;
  }

  Future<bool> _hasAccess(String? directory) async {
    if (!_androidPublic) return true;
    return await _storageChannel.invokeMethod<bool>('hasAccess', {
          'directory': directory,
        }) ??
        false;
  }

  Future<File?> _storedFile(
    Directory dir,
    String name, {
    bool materialize = true,
    String? directory,
  }) async {
    final file = File('${dir.path}/$name');
    if (_androidPublic) {
      final exists =
          await _storageChannel.invokeMethod<bool>('exists', {
            'name': name,
            'directory': directory,
          }) ??
          false;
      if (!exists) return null;
      if (!materialize) return file;
      if (!await file.exists()) {
        final temporary = File('${file.path}.${_readSequence++}.cachepart');
        try {
          final copied =
              await _storageChannel.invokeMethod<bool>('read', {
                'name': name,
                'path': temporary.path,
                'directory': directory,
              }) ??
              false;
          if (!copied) return null;
          await temporary.rename(file.path);
        } finally {
          if (await temporary.exists()) await temporary.delete();
        }
      }
    }
    return await file.exists() ? file : null;
  }

  Future<void> _publishFile(File file, String? directory) async {
    if (!_androidPublic) return;
    final written = await _storageChannel.invokeMethod<bool>('write', {
      'name': file.uri.pathSegments.last,
      'path': file.path,
      'directory': directory,
    });
    if (written != true) throw const DownloadDirectoryUnavailable();
  }

  Future<void> _deleteStoredFile(File file, String? directory) async {
    if (_androidPublic) {
      await _storageChannel.invokeMethod<bool>('delete', {
        'name': file.uri.pathSegments.last,
        'directory': directory,
      });
    }
    if (await file.exists()) await file.delete();
  }

  DownloadTask? taskFor(Song song, String? quality) => _tasks
      .where(
        (task) =>
            task.song.source == song.source &&
            task.song.id == song.id &&
            task.quality == quality,
      )
      .firstOrNull;

  Future<Directory> _downloadDirectory([DownloadTask? task]) async {
    if (!_androidPublic && task?.directory != null) {
      if (Platform.isMacOS && _systemStorage) {
        await _storageChannel.invokeMethod<void>('accessDirectory', {
          'directory': task!.directory,
        });
      }
      return Directory(task!.directory!).create(recursive: true);
    }
    final root = await _directory();
    return Directory('${root.path}/RengarMusic').create(recursive: true);
  }

  Future<File?> _fileOnDisk(
    DownloadTask task, {
    bool materialize = true,
  }) async {
    if (task.fileName == null) return null;
    final dir = await _downloadDirectory(task);
    return _storedFile(
      dir,
      task.fileName!,
      materialize: materialize,
      directory: task.directory,
    );
  }

  Future<File?> _existingFile(DownloadTask task) async =>
      task.status == DownloadStatus.completed ? _fileOnDisk(task) : null;

  /// The local file for a completed task, or null when it is unavailable.
  Future<File?> fileFor(DownloadTask task) => _existingFile(task);

  Future<File?> _sidecar(DownloadTask task, String suffix) async {
    if ((suffix == 'cover' && task.hasCover == false) ||
        (suffix == 'lyrics.json' && task.hasLyrics == false)) {
      return null;
    }
    final dir = await _downloadDirectory(task);
    return _storedFile(
      dir,
      '${_taskFileStem(task)}.$suffix',
      directory: task.directory,
    );
  }

  Future<String> _reserveFileName(
    DownloadTask task,
    Directory dir,
    String extension,
  ) async {
    final previous = _nameReservation;
    final done = Completer<void>();
    _nameReservation = done.future;
    await previous;
    try {
      final base = _songFileStem(task);
      for (var number = 1; ; number++) {
        final stem = number == 1 ? base : '$base ($number)';
        final reserved = _tasks.any(
          (other) =>
              !identical(other, task) &&
              other.fileName != null &&
              _taskFileStem(other).toLowerCase() == stem.toLowerCase(),
        );
        if (reserved ||
            _pendingNames.values.any(
              (name) => name.toLowerCase() == stem.toLowerCase(),
            )) {
          continue;
        }
        var exists = false;
        for (final name in [
          '$stem.$extension',
          '$stem.cover',
          '$stem.lyrics.json',
        ]) {
          if (await File('${dir.path}/$name').exists() ||
              await _storedFile(
                    dir,
                    name,
                    materialize: false,
                    directory: task.directory,
                  ) !=
                  null) {
            exists = true;
            break;
          }
        }
        if (exists) continue;
        _pendingNames[task.id] = stem;
        return '$stem.$extension';
      }
    } finally {
      done.complete();
    }
  }

  Future<File?> coverFor(DownloadTask task) => _sidecar(task, 'cover');

  Future<Map<String, dynamic>?> lyricsFor(DownloadTask task) async {
    final file = await _sidecar(task, 'lyrics.json');
    if (file == null) return null;
    try {
      final data = jsonDecode(await file.readAsString());
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (_) {
      return null;
    }
  }

  /// Checks one task and marks it as missing when its file was deleted.
  ///
  /// Returns whether the file can be played locally.
  Future<bool> verifyFile(DownloadTask task) async {
    if (!await _hasAccess(task.directory)) {
      throw const DownloadDirectoryUnavailable();
    }
    File? file;
    try {
      file = await _fileOnDisk(task, materialize: false);
    } on FileSystemException {
      throw const DownloadDirectoryUnavailable();
    } on PlatformException {
      throw const DownloadDirectoryUnavailable();
    }
    if (task.status == DownloadStatus.completed && file == null) {
      task.status = DownloadStatus.missing;
      task.error = '文件不存在，可重新下载';
      notifyListeners();
      await _save();
      return false;
    }
    if (task.status == DownloadStatus.missing && file != null) {
      task.status = DownloadStatus.completed;
      task.error = null;
      notifyListeners();
      await _save();
    }
    return file != null;
  }

  Future<void>? _verifying;

  /// Re-checks finished downloads, e.g. when the download page is opened.
  Future<void> verifyFiles() => _verifying ??= _verifyFilesInternal().whenComplete(
    () => _verifying = null,
  );

  Future<void> _verifyFilesInternal() async {
    final snapshot = List<DownloadTask>.of(_tasks);
    final accessCache = <String?, bool>{};
    Future<bool> hasAccessCached(String? directory) async {
      if (accessCache.containsKey(directory)) return accessCache[directory]!;
      final allowed = await _hasAccess(directory);
      accessCache[directory] = allowed;
      return allowed;
    }

    var changed = false;
    final candidates = <DownloadTask>[];
    for (final task in snapshot) {
      if (task.status != DownloadStatus.completed &&
          task.status != DownloadStatus.missing) {
        continue;
      }
      if (!await hasAccessCached(task.directory)) continue;
      if (_disposed) return;
      candidates.add(task);
    }

    const batchSize = 8;
    for (var i = 0; i < candidates.length && !_disposed; i += batchSize) {
      final batch = candidates.sublist(
        i,
        i + batchSize > candidates.length ? candidates.length : i + batchSize,
      );
      await Future.wait(
        batch.map((task) async {
          File? file;
          try {
            file = await _fileOnDisk(task, materialize: false);
          } catch (_) {
            return;
          }
          if (_disposed) return;
          if (task.status == DownloadStatus.completed && file == null) {
            task.status = DownloadStatus.missing;
            task.error = '文件不存在，可重新下载';
            changed = true;
          } else if (task.status == DownloadStatus.missing && file != null) {
            task.status = DownloadStatus.completed;
            task.error = null;
            changed = true;
          }
        }),
      );
    }
    if (changed && !_disposed) {
      notifyListeners();
      await _save();
    }
  }

  Future<void> _cleanupInterruptedParts(List<DownloadTask> interrupted) async {
    if (interrupted.isEmpty || _disposed) return;
    await Future.wait(
      interrupted.map((task) async {
        try {
          final dir = await _downloadDirectory(task);
          final partial = File('${dir.path}/${task.id}.part');
          if (await partial.exists()) await partial.delete();
        } catch (_) {
          // Keep the interrupted record if its directory is unavailable.
        }
      }),
    );
  }

  Future<void> load() => _loading ??= () async {
    var dirty = false;
    final interrupted = <DownloadTask>[];
    try {
      final data = await storage.readDownloads();
      if (data != null) {
        if (data['version'] != 1 || data['tasks'] is! List) {
          throw const FormatException();
        }
        _selectedDirectory = data['directory'] as String?;
        for (final item in data['tasks'] as List) {
          final task = DownloadTask.fromJson(
            Map<String, dynamic>.from(item as Map),
          );
          if (!RegExp(r'^[0-9]+$').hasMatch(task.id)) {
            throw const FormatException();
          }
          // Only accept filenames created by this manager.
          if (task.fileName != null &&
              !_validTaskFileName(task, task.fileName!)) {
            task.fileName = null;
            dirty = true;
          }
          if (task.status == DownloadStatus.downloading) {
            task.status = DownloadStatus.failed;
            task.error = '下载已中断，请重试';
            interrupted.add(task);
            dirty = true;
          }
          _tasks.add(task);
        }
      }
    } catch (_) {
      _readable = false;
    }
    if (!_disposed) {
      notifyListeners();
      if (dirty) await _save();
      if (_tasks.isNotEmpty) {
        unawaited(() async {
          await _cleanupInterruptedParts(interrupted);
          if (!_disposed) await verifyFiles();
        }());
      }
    }
  }();

  Future<bool> enqueue(Song song, String? quality) async {
    await load();
    if (_disposed) return false;
    if (!_readable) throw StateError('无法读取下载记录');
    if (taskFor(song, quality) != null) {
      return false;
    }
    if (!await ensureAccess(_selectedDirectory)) {
      throw const DownloadDirectoryUnavailable();
    }
    if (_disposed) return false;
    var id = DateTime.now().microsecondsSinceEpoch.toString();
    while (_tasks.any((t) => t.id == id)) {
      id = (int.parse(id) + 1).toString();
    }
    final task = DownloadTask(id: id, song: song, quality: quality)
      ..hasCover = false
      ..hasLyrics = false;
    if (_systemStorage && !Platform.isIOS) {
      task.directory = _androidPublic
          ? _selectedDirectory
          : (_selectedDirectory ?? await _defaultLocation());
    }
    _tasks.insert(0, task);
    notifyListeners();
    await _save();
    unawaited(_run(task));
    return true;
  }

  Future<void> retry(DownloadTask task) async {
    if (!_tasks.contains(task) ||
        (task.status != DownloadStatus.failed &&
            task.status != DownloadStatus.missing)) {
      return;
    }
    if (!await ensureAccess(task.directory)) return;
    task.status = DownloadStatus.downloading;
    task.received = 0;
    task.total = null;
    task.error = null;
    notifyListeners();
    await _save();
    unawaited(_run(task));
  }

  Future<void> remove(DownloadTask task) async {
    if (!await ensureAccess(task.directory)) return;
    if (!_tasks.remove(task)) return;
    _resolving.remove(task.id)?.cancel();
    _clients.remove(task.id)?.close(force: true);
    notifyListeners();
    await _save();
    final dir = await _downloadDirectory(task);
    if (task.fileName != null) {
      final file = File('${dir.path}/${task.fileName}');
      await _deleteStoredFile(file, task.directory);
    }
    final partial = File('${dir.path}/${task.id}.part');
    if (await partial.exists()) await partial.delete();
    for (final suffix in ['cover', 'lyrics.json']) {
      if ((suffix == 'cover' && task.hasCover == false) ||
          (suffix == 'lyrics.json' && task.hasLyrics == false)) {
        continue;
      }
      final file = File('${dir.path}/${_taskFileStem(task)}.$suffix');
      await _deleteStoredFile(file, task.directory);
    }
  }

  Future<void> _downloadMetadata(
    DownloadTask task,
    Directory dir,
    HttpClient client,
    bool Function() active,
  ) async {
    final cover = Uri.tryParse(task.song.cover ?? '');
    if (cover != null &&
        (cover.scheme == 'http' || cover.scheme == 'https') &&
        cover.host.isNotEmpty &&
        cover.userInfo.isEmpty) {
      try {
        client.userAgent = 'Mozilla/5.0';
        await retryRequest((_) async {
          final request = await client
              .getUrl(cover)
              .timeout(const Duration(seconds: 12));
          final response = await request.close().timeout(
            const Duration(seconds: 12),
            onTimeout: () {
              request.abort();
              throw TimeoutException('封面下载超时');
            },
          );
          if (response.statusCode == HttpStatus.ok) {
            final bytes = <int>[];
            await for (final chunk in response.timeout(
              const Duration(seconds: 12),
            )) {
              bytes.addAll(chunk);
              if (bytes.length > 10 * 1024 * 1024) {
                throw const FormatException();
              }
            }
            if (active() && bytes.isNotEmpty) {
              await _writeMetadata(task, dir, 'cover', bytes, active);
            }
          } else {
            await response.listen(null).cancel();
            throw HttpException('HTTP ${response.statusCode}');
          }
        }, cancelled: () => !active());
      } catch (_) {}
    }
    if (!active() || resolveLyrics == null) return;
    try {
      final document = await resolveLyrics!(task.song);
      if (active() && document != null) {
        await _writeMetadata(
          task,
          dir,
          'lyrics.json',
          utf8.encode(jsonEncode(document)),
          active,
        );
      }
    } catch (_) {}
  }

  Future<void> _writeMetadata(
    DownloadTask task,
    Directory dir,
    String suffix,
    List<int> bytes,
    bool Function() active,
  ) async {
    final file = File('${dir.path}/${_taskFileStem(task)}.$suffix');
    await file.create(exclusive: true);
    var published = false;
    var recorded = false;
    try {
      await file.writeAsBytes(bytes, flush: true);
      if (!active()) return;
      await _publishFile(file, task.directory);
      published = true;
      if (!active()) return;
      if (suffix == 'cover') {
        task.hasCover = true;
      } else {
        task.hasLyrics = true;
      }
      recorded = true;
      await _save();
    } finally {
      if (!recorded) {
        if (published) {
          await _deleteStoredFile(file, task.directory);
        } else if (await file.exists()) {
          await file.delete();
        }
      }
    }
  }

  Future<void> _save() async {
    if (!_readable) return;
    await storage.saveDownloads({
      'version': 1,
      'directory': _selectedDirectory,
      'tasks': _tasks.map((t) => t.toJson()).toList(),
    });
  }

  Future<void> _run(DownloadTask task) async {
    DownloadAddress? address;
    File? partial;

    HttpClient? client;
    Object? failure;
    bool active() => !_disposed && _tasks.contains(task);
    try {
      if (!active()) return;
      final cancellation = _resolving[task.id] = PluginCancellationToken();
      try {
        address = await resolve(task.song, task.quality, cancellation);
      } finally {
        _resolving.remove(task.id);
      }
      if (!active()) return;
      final uri = Uri.tryParse(address.url);
      if (uri == null ||
          !['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('无效的下载地址');
      }
      final dir = await _downloadDirectory(task);
      if (!active()) return;
      final file = partial = File('${dir.path}/${task.id}.part');
      final headers = address.headers;
      // 本地代理已在上游按音频分段重试，外层只等待结果。
      final localStream = address.close != null;
      final timeout = Duration(seconds: localStream ? 100 : 20);
      final response = await retryRequest((_) async {
        client?.close(force: true);
        final connection = HttpClient()..connectionTimeout = timeout;
        client = _clients[task.id] = connection;
        task.received = 0;
        task.total = null;
        final request = await connection.getUrl(uri).timeout(timeout);
        headers.forEach(request.headers.set);
        final response = await request.close().timeout(timeout);
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        task.total = response.contentLength > 0 ? response.contentLength : null;
        final output = await file.open(mode: FileMode.write);
        try {
          var lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
          await for (final chunk in response.timeout(timeout)) {
            if (!active()) return response;
            await output.writeFrom(chunk);
            task.received += chunk.length;
            final now = DateTime.now();
            if (now.difference(lastUpdate).inMilliseconds >= 150) {
              notifyListeners();
              lastUpdate = now;
            }
          }
        } finally {
          await output.close();
        }
        if (task.received == 0 ||
            (task.total != null && task.received != task.total)) {
          throw const HttpException('下载不完整');
        }
        return response;
      }, cancelled: () => !active() || localStream);
      if (!active()) return;
      final ext = RegExp(r'\.([a-zA-Z0-9]{1,5})$')
          .firstMatch(uri.path)
          ?.group(1)
          ?.toLowerCase();
      final mime = response.headers.contentType?.mimeType;
      final extension = switch (mime) {
        'audio/mpeg' => 'mp3',
        'audio/flac' || 'audio/x-flac' => 'flac',
        'audio/mp4' || 'audio/x-m4a' => 'm4a',
        'audio/ogg' => 'ogg',
        'audio/wav' || 'audio/x-wav' => 'wav',
        'audio/aac' => 'aac',
        _ =>
          (const [
                'mp3',
                'flac',
                'm4a',
                'ogg',
                'wav',
                'aac',
                'opus',
              ].contains(ext)
              ? ext!
              : 'audio'),
      };
      final name = await _reserveFileName(task, dir, extension);
      if (!active()) return;
      final destination = File('${dir.path}/$name');
      await destination.create(exclusive: true);
      try {
        await partial.rename(destination.path);
      } catch (_) {
        if (await destination.exists()) await destination.delete();
        rethrow;
      }
      if (!active()) {
        if (await destination.exists()) await destination.delete();
        return;
      }
      try {
        await _publishFile(destination, task.directory);
      } catch (_) {
        if (await destination.exists()) await destination.delete();
        rethrow;
      }
      if (!active()) {
        await _deleteStoredFile(destination, task.directory);
        return;
      }
      task.fileName = name;
      task.hasCover = false;
      task.hasLyrics = false;
      await _save();
      await _downloadMetadata(task, dir, client!, active);
      if (!active()) return;
      task.status = DownloadStatus.completed;
      notifyListeners();
      await _save();
    } catch (error) {
      failure = error;
    } finally {
      _pendingNames.remove(task.id);

      client?.close(force: true);
      address?.close?.call();
      if (identical(_clients[task.id], client)) _clients.remove(task.id);
      if (partial != null && await partial.exists()) await partial.delete();
    }
    if (failure != null && active()) {
      task.status = DownloadStatus.failed;
      task.error = '下载失败，请检查音源或网络后重试';
      AppErrors.report(failure, fallback: task.error);
      notifyListeners();
      await _save();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final token in _resolving.values) {
      token.cancel();
    }
    _resolving.clear();
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
    super.dispose();
  }
}
