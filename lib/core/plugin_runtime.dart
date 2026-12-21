import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'plugin_manifest.dart';
import 'source_download.dart';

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
    required String manifestJson,
    required String providerId,
    required String query,
  }) async {
    final result = await searchPage(
      manifestJson: manifestJson,
      providerId: providerId,
      query: query,
    );
    return (result['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> searchPage({
    required String manifestJson,
    required String providerId,
    required String query,
    String? cursor,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'search',
    query: query,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> searchPlaylists({
    required String manifestJson,
    required String providerId,
    required String query,
    String? cursor,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'playlist.search',
    query: query,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> resolve({
    required String manifestJson,
    required String providerId,
    required String id,
    String? quality,

    PluginCancellationToken? cancellationToken,
  }) async {
    final result = await _run(
      manifestJson: manifestJson,
      providerId: providerId,
      operation: 'music.resolve',
      id: id,
      quality: quality,
      cancellationToken: cancellationToken,
    );
    return result;
  }

  Future<Map<String, dynamic>> lyrics({
    required String manifestJson,
    required String providerId,
    required String id,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'lyrics.get',
    id: id,
  );

  Future<Map<String, dynamic>> playlistCategories({
    required String manifestJson,
    required String providerId,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'playlist.categories',
  );

  Future<Map<String, dynamic>> playlistList({
    required String manifestJson,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'playlist.list',
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> playlistGet({
    required String manifestJson,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'playlist.detail',
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> chartList({
    required String manifestJson,
    required String providerId,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'rank.list',
  );

  Future<Map<String, dynamic>> chartTracks({
    required String manifestJson,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    manifestJson: manifestJson,
    providerId: providerId,
    operation: 'rank.detail',
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> _run({
    required String manifestJson,
    required String providerId,
    required String operation,
    String? query,
    String? id,
    String? quality,
    String? cursor,
    PluginCancellationToken? cancellationToken,
  }) async {
    final manifest = PluginManifest.parse(manifestJson);
    final provider = manifest.providers
        .where((p) => p.id == providerId)
        .firstOrNull;
    if (provider == null || !provider.capabilities.contains(operation)) {
      throw const FormatException('平台未声明该能力');
    }
    if (cancellationToken?.isCancelled == true) {
      throw const PluginOperationCancelled();
    }
    final client = HttpClient();
    Future<Map<String, dynamic>> send() async {
      final request = await client.postUrl(manifest.endpoint);
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({
            'apiVersion': 1,
            'provider': providerId,
            'action': operation,
            'query': ?query,
            'id': ?id,
            'cursor': ?cursor,
            'quality': ?quality,
          }),
        ),
      );
      final response = await request.close();
      if (response.statusCode != 200) {
        throw PluginException('音源请求失败（HTTP ${response.statusCode}）');
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > maxSourceBytes) {
          throw const PluginException('音源响应超过 4 MB');
        }
        bytes.addAll(chunk);
      }
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map<String, dynamic>) throw const FormatException();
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
      if (items is! List ||
          (data['nextCursor'] != null && data['nextCursor'] is! String)) {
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
              error is FormatException ? '音源响应格式无效' : '音源请求失败，请检查网络或服务状态',
            );
      _errors.add(failure.message);
      throw failure;
    } finally {
      client.close(force: true);
    }
  }
}
