import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/services.dart';

import 'source_download.dart';

/// Native code holds launch requests until the music library is ready.
class SourceFiles {
  SourceFiles({
    required this.busy,
    required this.onFile,
    required this.onError,
  });

  final bool Function() busy;
  final Future<void> Function(List<int>) onFile;
  final void Function(String) onError;
  static const _channel = MethodChannel('rengar_music/source_files');
  bool _active = false;
  bool _reading = false;
  bool _pending = false;
  Uint8List? _waiting;

  Future<void> start() {
    _active = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') resume();
    });
    return resume();
  }

  Future<void> resume() async {
    if (!_active) return;
    _pending = true;
    if (_reading || busy()) return;
    _reading = true;
    try {
      while (_active && _pending && !busy()) {
        _pending = false;
        try {
          final item = _waiting ?? await _channel.invokeMethod<Object>('take');
          if (item == null) continue;
          _pending = true;
          final bytes = item is String
              ? await _readPath(item)
              : item as Uint8List;
          if (busy()) {
            _waiting = bytes;
            return;
          }
          _waiting = null;
          if (_active) await onFile(bytes);
        } on MissingPluginException {
          return;
        } on PlatformException catch (error) {
          _pending = error.code == 'read_failed';
          onError('无法读取音源，请选择可访问的 JS 文件');
        } on FileSystemException {
          onError('无法读取音源，请检查文件是否存在');
        }
      }
    } finally {
      _reading = false;
    }
  }

  // Windows forwards a path. Read at most one byte beyond the size limit.
  Future<Uint8List> _readPath(String path) async {
    if (!path.toLowerCase().endsWith('.js')) throw FileSystemException();
    final bytes = BytesBuilder(copy: false);
    await File(path).openRead(0, maxSourceBytes + 1).forEach(bytes.add);
    return bytes.takeBytes();
  }

  void dispose() {
    if (_active) _channel.setMethodCallHandler(null);
    _active = false;
  }
}
