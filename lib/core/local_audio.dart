import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rengar_music/core/music_models.dart';

const _channel = MethodChannel('rengar_music/local_audio');
const _extensions = [
  'mp3',
  'flac',
  'wav',
  'm4a',
  'aac',
  'ogg',
  'opus',
  'aiff',
  'aif',
  'caf',
];
final _validId = RegExp(r'^[a-f0-9]{64}\.[a-z0-9]+$');

Future<Directory> _directory() async => Directory(
  '${(await getApplicationSupportDirectory()).path}/imported_audio',
);

Future<File> importedFile(String id) async {
  if (!_validId.hasMatch(id) || !_extensions.contains(id.split('.').last)) {
    throw const FormatException('无效的本地歌曲');
  }
  return File('${(await _directory()).path}/$id');
}

typedef AudioInput = ({String name, Future<void> Function(File) copy});

Stream<AudioInput> _pick(bool folder) async* {
  if (!folder) {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _extensions,
    );
    for (final file in files) {
      yield (
        name: file.name,
        copy: (out) =>
            file.readAsByteStream().cast<List<int>>().pipe(out.openWrite()),
      );
    }
    return;
  }
  final path = Platform.isIOS
      ? await _channel.invokeMethod<String>('openFolder')
      : (await FilePicker.pickDirectory())?.toString();
  if (path == null) return;
  if (Platform.isAndroid) {
    final entries = await _channel.invokeMapMethod<String, String>(
      'list',
      path,
    );
    for (final entry in entries!.entries) {
      yield (
        name: entry.value,
        copy: (out) =>
            _channel.invokeMethod<void>('copy', [entry.key, out.path]),
      );
    }
    return;
  }
  try {
    final root = Platform.isIOS
        ? Directory(path)
        : Directory.fromUri(Uri.parse(path));
    await for (final file in root.list(recursive: true, followLinks: false)) {
      if (file is File) {
        yield (
          name: file.uri.pathSegments.last,
          copy: (out) async {
            await file.copy(out.path);
          },
        );
      }
    }
  } finally {
    if (Platform.isIOS) await _channel.invokeMethod<void>('closeFolder');
  }
}

Future<String> _digest(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).first).toString(),
);

Future<({List<Song> songs, int failed})> pickLocalAudio(bool folder) async {
  final dir = await (await _directory()).create(recursive: true);
  return importAudio(_pick(folder), dir);
}

Future<({List<Song> songs, int failed})> importAudio(
  Stream<AudioInput> inputs,
  Directory dir,
) async {
  final songs = <Song>[];
  var failed = 0;
  final temp = await dir.createTemp();
  final part = File('${temp.path}/audio.part');
  try {
    await for (final input in inputs) {
      final dot = input.name.lastIndexOf('.');
      if (dot <= 0) continue;
      final ext = input.name.substring(dot + 1).toLowerCase();
      if (!_extensions.contains(ext)) continue;
      try {
        await input.copy(part);
        if (await part.length() == 0) throw const FormatException();
        final id = '${await _digest(part.path)}.$ext';
        final target = File('${dir.path}/$id');
        if (!await target.exists()) await part.rename(target.path);
        songs.add(
          Song(
            id: id,
            title: input.name.substring(0, dot),
            artist: '本地歌曲',
            source: 'local',
          ),
        );
      } catch (_) {
        failed++;
      }
    }
  } catch (_) {
    failed++;
  } finally {
    await temp.delete(recursive: true);
  }
  return (songs: songs, failed: failed);
}
