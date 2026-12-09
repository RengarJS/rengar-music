import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Local, bounded diagnostics. Logging failures must never break the app.
class DiagnosticLog {
  DiagnosticLog({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static final instance = DiagnosticLog();
  static const maxCharacters = 200000;
  static const maxEntries = 100;
  static final _entryHeader = RegExp(
    r'^\[\d{4}-\d{2}-\d{2}T[^\]\r\n]+\] [^\r\n]+\r?$',
    multiLine: true,
  );

  static String _limit(String contents) {
    var headers = _entryHeader.allMatches(contents).toList();
    if (headers.length > maxEntries) {
      contents = contents.substring(headers[headers.length - maxEntries].start);
      headers = _entryHeader.allMatches(contents).toList();
    }
    if (contents.length > maxCharacters) {
      final minimumStart = contents.length - maxCharacters;
      final next = headers
          .where((header) => header.start >= minimumStart)
          .firstOrNull;
      contents = contents.substring(next?.start ?? minimumStart);
    }
    return contents;
  }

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
          final existing = await file.exists() ? await file.readAsString() : '';
          final addition = entry.length > maxCharacters
              ? entry.substring(0, maxCharacters)
              : entry;
          await file.writeAsString(_limit(existing + addition), flush: true);
        })
        .catchError((Object _) {});
  }

  Future<String> read() {
    final action = _pending.then((_) async {
      final file = File('${(await _directory()).path}/diagnostic.log');
      if (!await file.exists()) return '';
      final existing = await file.readAsString();
      final limited = _limit(existing);
      if (limited != existing) await file.writeAsString(limited, flush: true);
      return limited;
    });
    _pending = action.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return action;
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
