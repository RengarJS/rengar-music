import 'dart:async';

import 'package:flutter/services.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/diagnostic_log.dart';

/// Reports handled application errors through the same channel as uncaught errors.
class AppErrors {
  static final _errors = StreamController<String>.broadcast();
  static Stream<String> get stream => _errors.stream;

  static void report(
    Object error, {
    String? fallback,
    StackTrace? stack,
    String? context,
  }) {
    if (error is! PluginOperationCancelled) {
      DiagnosticLog.instance.record(
        '应用错误',
        error,
        stack: stack ?? (error is PluginException ? error.stack : null),
        context: context,
      );
    }
    // PluginRuntime already reports plugin errors before rethrowing them.
    if (error is PluginException || error is PluginOperationCancelled) return;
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
