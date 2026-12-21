import 'dart:async';
import 'dart:isolate';

import 'plugin_manifest.dart';
import 'plugin_engine.dart';

class PluginOperationCancelled implements Exception {
  const PluginOperationCancelled();
}

class PluginException extends FormatException {
  const PluginException(super.message);
}

class PluginCancellationToken {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}

class PluginRuntime {
  const PluginRuntime();
  static final _errors = StreamController<String>.broadcast(sync: true);
  static Stream<String> get errors => _errors.stream;

  Future<List<Map<String, dynamic>>> search({
    required String script,
    required String providerId,
    required String query,
  }) async {
    final result = await searchPage(
      script: script,
      providerId: providerId,
      query: query,
    );
    return (result['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> searchPage({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'search',
    query: query,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> searchPlaylists({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlist.search',
    query: query,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required String id,
    String? quality,
    PluginCancellationToken? cancellationToken,
  }) async {
    final result = await _run(
      script: script,
      providerId: providerId,
      operation: 'music.resolve',
      id: id,
      quality: quality,
      cancellationToken: cancellationToken,
    );
    return result;
  }

  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required String id,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'lyrics.get',
    id: id,
  );

  Future<Map<String, dynamic>> playlistCategories({
    required String script,
    required String providerId,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlist.categories',
  );

  Future<Map<String, dynamic>> playlistList({
    required String script,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlist.list',
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> playlistGet({
    required String script,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlist.detail',
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> chartList({
    required String script,
    required String providerId,
  }) => _run(script: script, providerId: providerId, operation: 'rank.list');

  Future<Map<String, dynamic>> chartTracks({
    required String script,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'rank.detail',
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> _run({
    required String script,
    required String providerId,
    required String operation,
    String? query,
    String? id,
    String? quality,
    String? cursor,
    PluginCancellationToken? cancellationToken,
  }) async {
    if (cancellationToken?.isCancelled == true) {
      throw const PluginOperationCancelled();
    }
    final port = ReceivePort();
    SendPort? cancel;
    var finished = false;
    port.listen((message) {
      cancel = message as SendPort;
      if (finished) cancel!.send(null);
    });
    Future<Map<String, dynamic>> send() async {
      final (manifest, data) = await PluginEngine.invoke(script, operation, {
        'provider': providerId,
        'query': ?query,
        'id': ?id,
        'cursor': ?cursor,
        'quality': ?quality,
      }, port.sendPort).whenComplete(port.close);
      if (operation == 'music.resolve') {
        if (data['stream'] != null) throw const PluginException('v1 只支持音频直链');
        if (data['error'] is Map) return {'ok': false, 'error': data['error']};
        final headers = data['headers'];
        if (headers != null &&
            (headers is! Map ||
                headers.values.any(
                  (value) =>
                      value is! String || value.contains(RegExp(r'[\r\n]')),
                ))) {
          throw const FormatException();
        }
        return {
          'ok': true,
          'url': pluginUrl(data['url']).toString(),
          'requestHeaders': data['headers'],
        };
      }
      if (operation == 'lyrics.get') {
        final lines = data['lines'];
        if (lines is! List ||
            lines.any((line) => line is! Map || line['startTimeMs'] is! int) ||
            (data['offsetMs'] != null && data['offsetMs'] is! int)) {
          throw const FormatException();
        }
        return data;
      }
      final items = data['items'];
      final cursorValue = data['nextCursor'];
      if (items is! List ||
          (cursorValue != null &&
              (cursorValue is! String ||
                  cursorValue.isEmpty ||
                  cursorValue == cursor))) {
        throw const FormatException();
      }
      for (final item in items) {
        if (item is! Map ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty ||
            item['title'] is! String ||
            (item['title'] as String).trim().isEmpty) {
          throw const FormatException();
        }
        if (item['durationMs'] != null &&
            (item['durationMs'] is! int ||
                item['durationMs'] < 0 ||
                item['durationMs'] > 2147483647)) {
          throw const FormatException();
        }
        final owner = item['provider'] ?? providerId;
        if (!manifest.providers.any((p) => p.id == owner)) {
          throw const FormatException();
        }
        item['provider'] = owner;
        if (item['cover'] != null) pluginUrl(item['cover']);
        for (final key in ['artists', 'qualities']) {
          final values = item[key];
          if (values != null &&
              (values is! List ||
                  values.any((v) => v is! String || v.trim().isEmpty))) {
            throw const FormatException();
          }
        }
        for (final key in ['album', 'subtitle']) {
          if (item[key] != null && item[key] is! String) {
            throw const FormatException();
          }
        }
        final count = item['trackCount'];
        if (count != null && (count is! int || count < 0)) {
          throw const FormatException();
        }
      }
      return data;
    }

    try {
      return await Future.any<Map<String, dynamic>>([
        send(),
        if (cancellationToken != null)
          cancellationToken.whenCancelled.then<Map<String, dynamic>>(
            (_) => throw const PluginOperationCancelled(),
          ),
      ]).timeout(const Duration(seconds: 15));
    } on PluginOperationCancelled {
      rethrow;
    } catch (error) {
      final failure = error is PluginException
          ? error
          : PluginException(
              error is TimeoutException ? '插件执行超时' : '插件调用失败，请检查方法和返回格式',
            );
      _errors.add(failure.message);
      throw failure;
    } finally {
      finished = true;
      cancel?.send(null);
    }
  }
}
