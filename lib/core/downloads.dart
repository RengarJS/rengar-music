import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';

enum DownloadStatus { downloading, completed, failed, missing }

class DownloadTask {
  DownloadTask({required this.id, required this.song, required this.quality});
  final String id;
  final Song song;
  final String? quality;
  DownloadStatus status = DownloadStatus.downloading;
  int received = 0;
  int? total;
  String? fileName;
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
    task.error = json['error'] as String?;
    return task;
  }
}

class DownloadAddress {
  const DownloadAddress(this.url, [this.headers = const {}]);
  final String url;
  final Map<String, String> headers;
}

typedef DownloadResolver = Future<DownloadAddress> Function(
  Song song,
  String? quality,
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
    if (Platform.isIOS) {
      final path = await _storageChannel.invokeMethod<String>('root');
      if (path == null) throw const DownloadDirectoryUnavailable();
      return Directory(path);
    }
    if (Platform.isAndroid) return getTemporaryDirectory();
    throw UnsupportedError('不支持的下载平台');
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
  final Map<String, HttpClient> _clients = {};
  Future<void>? _loading;
  bool _disposed = false;
  bool _readable = true;
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  Future<bool> ensureAccess() async {
    if (!_systemStorage) return true;
    if (Platform.isIOS) {
      return await _storageChannel.invokeMethod<String>('ensureAccess') != null;
    }
    if (Platform.isAndroid) {
      return await _storageChannel.invokeMethod<bool>('ensureAccess') ?? false;
    }
    return true;
  }

  Future<File?> _storedFile(
    Directory dir,
    String name, {
    bool materialize = true,
  }) async {
    final file = File('${dir.path}/$name');
    if (_androidPublic) {
      final exists =
          await _storageChannel.invokeMethod<bool>('exists', {'name': name}) ??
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

  Future<void> _publishFile(File file) async {
    if (!_androidPublic) return;
    await _storageChannel.invokeMethod<bool>('write', {
      'name': file.uri.pathSegments.last,
      'path': file.path,
    });
  }

  Future<void> _deleteStoredFile(File file) async {
    if (_androidPublic) {
      await _storageChannel.invokeMethod<bool>('delete', {
        'name': file.uri.pathSegments.last,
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

  Future<Directory> _downloadDirectory() async {
    final root = await _directory();
    return Directory('${root.path}/RengarMusic').create(recursive: true);
  }

  Future<File?> _fileOnDisk(
    DownloadTask task, {
    bool materialize = true,
  }) async {
    if (task.fileName == null) return null;
    final dir = await _downloadDirectory();
    return _storedFile(dir, task.fileName!, materialize: materialize);
  }

  Future<File?> _existingFile(DownloadTask task) async =>
      task.status == DownloadStatus.completed ? _fileOnDisk(task) : null;

  /// The local file for a completed task, or null when it is unavailable.
  Future<File?> fileFor(DownloadTask task) => _existingFile(task);

  Future<File?> _sidecar(DownloadTask task, String suffix) async {
    try {
      final dir = await _downloadDirectory();
      return await _storedFile(dir, '${task.id}.$suffix');
    } on DownloadDirectoryUnavailable {
      return null;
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
    final file = await _fileOnDisk(task, materialize: false);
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

  /// Re-checks finished downloads, e.g. when the download page is opened.
  Future<void> verifyFiles() async {
    if (_systemStorage &&
        Platform.isIOS &&
        await _storageChannel.invokeMethod<String>('root') == null) {
      return;
    }
    if (_androidPublic &&
        !(await _storageChannel.invokeMethod<bool>('hasAccess') ?? false)) {
      return;
    }
    var changed = false;
    for (final task in List<DownloadTask>.of(_tasks)) {
      if (task.status != DownloadStatus.completed &&
          task.status != DownloadStatus.missing) {
        continue;
      }
      final file = await _fileOnDisk(task, materialize: false);
      if (task.status == DownloadStatus.completed && file == null) {
        task.status = DownloadStatus.missing;
        task.error = '文件不存在，可重新下载';
        changed = true;
      } else if (task.status == DownloadStatus.missing && file != null) {
        task.status = DownloadStatus.completed;
        task.error = null;
        changed = true;
      }
    }
    if (changed && !_disposed) {
      notifyListeners();
      await _save();
    }
  }

  Future<void> load() => _loading ??= () async {
    try {
      final data = await storage.readDownloads();
      if (data != null) {
        if (data['version'] != 1 || data['tasks'] is! List) {
          throw const FormatException();
        }
        final canCheckAndroid =
            !_androidPublic ||
            (await _storageChannel.invokeMethod<bool>('hasAccess') ?? false);
        for (final item in data['tasks'] as List) {
          final task = DownloadTask.fromJson(
            Map<String, dynamic>.from(item as Map),
          );
          if (!RegExp(r'^[0-9]+$').hasMatch(task.id)) {
            throw const FormatException();
          }
          // Only accept filenames created by this manager.
          if (task.fileName != null &&
              (!RegExp(r'^[0-9]+\.[a-z0-9]+$').hasMatch(task.fileName!) ||
                  !task.fileName!.startsWith('${task.id}.'))) {
            task.fileName = null;
          }
          if (task.status == DownloadStatus.downloading) {
            task.status = DownloadStatus.failed;
            task.error = '下载已中断，请重试';
            try {
              final dir = await _downloadDirectory();
              final partial = File('${dir.path}/${task.id}.part');
              if (await partial.exists()) await partial.delete();
            } on DownloadDirectoryUnavailable {
              // The directory can be reauthorized when the user downloads.
            }
          } else if (task.status == DownloadStatus.completed ||
              task.status == DownloadStatus.missing) {
            if (!canCheckAndroid) {
              _tasks.add(task);
              continue;
            }
            try {
              final file = await _fileOnDisk(task, materialize: false);
              if (file == null) {
                task.status = DownloadStatus.missing;
                task.error = '文件不存在，可重新下载';
              } else if (task.status == DownloadStatus.missing) {
                task.status = DownloadStatus.completed;
                task.error = null;
              }
            } on DownloadDirectoryUnavailable {
              // Do not treat a folder that needs authorization as missing.
            }
          }
          _tasks.add(task);
        }
      }
    } catch (_) {
      _readable = false;
    }
    if (!_disposed) {
      notifyListeners();
      await _save();
    }
  }();

  Future<bool> enqueue(Song song, String? quality) async {
    await load();
    if (_disposed) return false;
    if (!_readable) throw StateError('无法读取下载记录');
    if (taskFor(song, quality) != null) {
      return false;
    }
    if (!await ensureAccess()) throw const DownloadDirectoryUnavailable();
    if (_disposed) return false;
    var id = DateTime.now().microsecondsSinceEpoch.toString();
    while (_tasks.any((t) => t.id == id)) {
      id = (int.parse(id) + 1).toString();
    }
    final task = DownloadTask(id: id, song: song, quality: quality);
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
    if (!await ensureAccess()) return;
    task.status = DownloadStatus.downloading;
    task.received = 0;
    task.total = null;
    task.error = null;
    notifyListeners();
    await _save();
    unawaited(_run(task));
  }

  Future<void> remove(DownloadTask task) async {
    if (!await ensureAccess()) return;
    if (!_tasks.remove(task)) return;
    _clients.remove(task.id)?.close(force: true);
    notifyListeners();
    await _save();
    final dir = await _downloadDirectory();
    if (task.fileName != null) {
      final file = File('${dir.path}/${task.fileName}');
      await _deleteStoredFile(file);
    }
    final partial = File('${dir.path}/${task.id}.part');
    if (await partial.exists()) await partial.delete();
    for (final suffix in ['cover', 'lyrics.json']) {
      final file = File('${dir.path}/${task.id}.$suffix');
      await _deleteStoredFile(file);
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
        final request = await client
            .getUrl(cover)
            .timeout(const Duration(seconds: 12));
        final response = await request.close().timeout(
          const Duration(seconds: 12),
        );
        if (response.statusCode == HttpStatus.ok) {
          final bytes = <int>[];
          await for (final chunk in response.timeout(
            const Duration(seconds: 12),
          )) {
            bytes.addAll(chunk);
            if (bytes.length > 10 * 1024 * 1024) throw const FormatException();
          }
          if (active() && bytes.isNotEmpty) {
            final file = File('${dir.path}/${task.id}.cover');
            await file.writeAsBytes(bytes, flush: true);
            if (active()) await _publishFile(file);
            if (!active()) await _deleteStoredFile(file);
          }
        } else {
          await response.drain<void>();
        }
      } catch (_) {}
    }
    if (!active() || resolveLyrics == null) return;
    try {
      final document = await resolveLyrics!(task.song)
          .timeout(const Duration(seconds: 20));
      if (active() && document != null) {
        final file = File('${dir.path}/${task.id}.lyrics.json');
        await file.writeAsString(jsonEncode(document), flush: true);
        if (active()) await _publishFile(file);
        if (!active()) await _deleteStoredFile(file);
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    if (!_readable) return;
    await storage.saveDownloads({
      'version': 1,
      'tasks': _tasks.map((t) => t.toJson()).toList(),
    });
  }

  Future<void> _run(DownloadTask task) async {
    File? partial;
    RandomAccessFile? output;
    HttpClient? client;
    var failed = false;
    bool active() => !_disposed && _tasks.contains(task);
    try {
      final address = await resolve(task.song, task.quality);
      if (!active()) return;
      final uri = Uri.tryParse(address.url);
      if (uri == null ||
          !['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('无效的下载地址');
      }
      final dir = await _downloadDirectory();
      if (!active()) return;
      partial = File('${dir.path}/${task.id}.part');
      client = HttpClient();
      _clients[task.id] = client;
      final request = await client.getUrl(uri);
      address.headers.forEach(request.headers.set);
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      task.total = response.contentLength > 0 ? response.contentLength : null;
      output = await partial.open(mode: FileMode.write);
      var lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final chunk in response) {
        if (!active()) return;
        await output.writeFrom(chunk);
        task.received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastUpdate).inMilliseconds >= 150) {
          notifyListeners();
          lastUpdate = now;
        }
      }
      await output.close();
      output = null;
      if (!active()) return;
      if (task.received == 0 ||
          (task.total != null && task.received != task.total)) {
        throw const FormatException('下载不完整');
      }
      await _downloadMetadata(task, dir, client, active);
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
      task.fileName = '${task.id}.$extension';
      final destination = File('${dir.path}/${task.fileName}');
      if (await destination.exists()) await destination.delete();
      await partial.rename(destination.path);
      if (active()) await _publishFile(destination);
      if (!active()) {
        final file = File('${dir.path}/${task.fileName}');
        await _deleteStoredFile(file);
        return;
      }
      task.status = DownloadStatus.completed;
      notifyListeners();
      await _save();
    } catch (_) {
      failed = true;
    } finally {
      await output?.close();
      client?.close(force: true);
      if (identical(_clients[task.id], client)) _clients.remove(task.id);
      if (partial != null && await partial.exists()) await partial.delete();
    }
    if (failed && active()) {
      task.status = DownloadStatus.failed;
      task.error = '下载失败，请检查音源或网络后重试';
      notifyListeners();
      await _save();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final client in _clients.values) {
      client.close(force: true);
    }
    _clients.clear();
    super.dispose();
  }
}
