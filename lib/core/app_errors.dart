import 'dart:async';

import 'package:flutter/services.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

/// Reports handled application errors through the same channel as uncaught errors.
class AppErrors {
  static final _errors = StreamController<String>.broadcast();
  static Stream<String> get stream => _errors.stream;

  static void report(Object error, {String? fallback}) {
    // CeruRuntime already reports plugin errors before rethrowing them.
    if (error is CeruPluginException || error is CeruOperationCancelled) return;
    final message = switch (error) {
      FormatException(:final message) when message.isNotEmpty => message,
      PlatformException(:final message)
          when message != null && message.isNotEmpty =>
        message,
      _ =>
        fallback ??
            error.toString().replaceFirst(
              RegExp(r'^(Exception|Bad state):\s*'),
              '',
            ),
    };
    _errors.add(message.isEmpty ? (fallback ?? '操作失败') : message);
  }
}
