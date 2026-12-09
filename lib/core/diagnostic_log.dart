import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Local, bounded diagnostics. Logging failures must never break the app.
class DiagnosticLog {
  DiagnosticLog({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static final instance = DiagnosticLog();
  static const maxCharacters = 200000;
  final Future<Directory> Function() _directory;
  Future<void> _pending = Future.value();

  String _sanitize(Object value) => value
      .toString()
      .replaceAll(RegExp(r'https?://[^\s<>"\)]+'), '[网址已隐藏]')
      .replaceAllMapped(
        RegExp(
          r'(authorization|cookie|token|password|secret)(\s*[:=]\s*)[^\s,;]+',
          caseSensitive: false,
        ),
        (match) => '${match[1]}${match[2]}[已隐藏]',
      );

  void record(
    String category,
    Object error, {
    StackTrace? stack,
    String? context,
  }) {
    final entry =
        '[${DateTime.now().toIso8601String()}] $category\n'
        '${context == null ? '' : '${_sanitize(context)}\n'}'
        '${_sanitize(error)}\n${stack == null ? '' : '${_sanitize(stack)}\n'}\n';
    _pending = _pending
        .then((_) async {
          final file = File('${(await _directory()).path}/diagnostic.log');
          await file.parent.create(recursive: true);
          var existing = await file.exists() ? await file.readAsString() : '';
          existing += entry.length > maxCharacters
              ? entry.substring(0, maxCharacters)
              : entry;
          if (existing.length > maxCharacters) {
            final start = existing.length - maxCharacters;
            final boundary = existing.indexOf('\n[', start);
            existing = boundary < 0
                ? existing.substring(start)
                : existing.substring(boundary + 1);
          }
          await file.writeAsString(existing, flush: true);
        })
        .catchError((Object _) {});
  }

  Future<String> read() async {
    await _pending;
    final file = File('${(await _directory()).path}/diagnostic.log');
    return await file.exists() ? file.readAsString() : '';
  }

  Future<void> clear() {
    final action = _pending.then((_) async {
      final file = File('${(await _directory()).path}/diagnostic.log');
      if (await file.exists()) await file.delete();
    });
    _pending = action.catchError((Object _) {});
    return action;
  }
}
