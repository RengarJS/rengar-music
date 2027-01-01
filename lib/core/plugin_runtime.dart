import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'music_models.dart';
import 'plugin_manifest.dart';
import 'plugin_engine.dart';
import 'request_retry.dart';

class PluginOperationCancelled implements Exception {
  const PluginOperationCancelled();
}

class PluginException extends FormatException {
  const PluginException(
    super.message, {
    this.operation,
    this.providerId,
    this.stack,
  });
  final StackTrace? stack;
  final String? operation;
  final String? providerId;

  @override
  String toString() => operation == null
      ? super.toString()
      : '${super.toString()} [$operation / ${providerId ?? "聚合"}]';
}

class PluginCancellationToken {
  final Completer<void> _cancelled = Completer<void>();
  PluginAttempts? resolveAttempts;

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}

class PluginRuntime {
  const PluginRuntime({this._largePages});
  // 热重载前已创建的实例没有初始化新增字段。
  final bool? _largePages;
  bool get largePages => _largePages ?? false;

  static final _errors = StreamController<String>.broadcast(sync: true);
  static Stream<String> get errors => _errors.stream;

  static void report(PluginException failure) => _errors.add(failure.message);

  static PluginException _failure(
    Object error,
    StackTrace stack,
    String operation,
    String? providerId,
  ) {
    // Only expose known host messages, never arbitrary plugin or network errors.
    final message = switch (error) {
      PluginException() => error.message,
      TimeoutException() => '插件执行超时',
      FormatException(:final message)
          when const {
            '音源接口错误',
            '插件脚本执行异常',
            '插件方法未返回有效对象',
            '插件超出请求限制',
            '平台未声明该能力',
            '搜索分类未声明或不支持分页',
            '插件执行超时',
            '插件已关闭',
            '插件执行失败或返回值过大',
            '插件地址须使用 HTTPS 或本机调试地址',
            '歌曲资源标识无效',
            '音频处理结果无效',
            '音频处理器改变了数据长度',
          }.contains(message) =>
        message,
      FormatException() => switch (operation) {
        'lyrics.get' => '插件返回的歌词格式无效',
        'music.resolve' => '插件返回的播放信息无效',
        'audio.transform' => '插件返回的音频数据无效',
        _ => '插件数据格式无效',
      },
      _ => '插件调用失败，请稍后重试',
    };
    return PluginException(
      message,
      stack: stack,
      operation: operation,
      providerId: providerId,
    );
  }

  Future<Map<String, dynamic>> search({
    PluginCancellationToken? cancellationToken,
    required String script,
    String? providerId,
    required String query,
    String type = 'song',
    String? cursor,
    bool silent = false,
  }) => _run(
    cancellationToken: cancellationToken,
    silent: silent,
    script: script,
    providerId: providerId,
    operation: 'search',
    extra: {'pageSize': largePages ? 30 : 20},
    query: query,
    type: type,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    String? quality,
    bool silent = false,
    PluginCancellationToken? cancellationToken,
  }) async {
    final result = await _run(
      script: script,
      providerId: providerId,
      operation: 'music.resolve',
      silent: silent,
      id: id,
      extra: {if (identifiers.isNotEmpty) 'identifiers': identifiers},
      quality: quality,
      cancellationToken: cancellationToken,
    );
    return result;
  }

  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    bool silent = false,
  }) => _run(
    silent: silent,
    script: script,
    providerId: providerId,
    operation: 'lyrics.get',
    id: id,
    extra: {if (identifiers.isNotEmpty) 'identifiers': identifiers},
  );

  Future<List<int>> transformAudio({
    required String script,
    required String providerId,
    required Map<String, dynamic> info,
    required int offset,
    required List<int> bytes,
    PluginCancellationToken? cancellationToken,
  }) async {
    final result = await _run(
      script: script,
      providerId: providerId,
      operation: 'audio.transform',
      extra: {'info': info, 'offset': offset, 'data': base64Encode(bytes)},
      cancellationToken: cancellationToken,
    );
    final output = base64Decode(result['data'] as String);
    if (output.length != bytes.length) {
      throw const FormatException('音频处理器改变了数据长度');
    }
    return output;
  }

  /// Opens a reusable Worker session for streaming `audio.transform` chunks.
  PluginAudioTransform openAudioTransform({
    required String script,
    required String providerId,
    required Map<String, dynamic> info,
  }) => PluginAudioTransform._(script, providerId, info);

  Future<Map<String, dynamic>> discover({
    PluginCancellationToken? cancellationToken,
    required String script,
    String? providerId,
  }) => _run(
    cancellationToken: cancellationToken,
    script: script,
    providerId: providerId,
    operation: 'discover',
  );

  Future<Map<String, dynamic>> playlistList({
    PluginCancellationToken? cancellationToken,
    required String script,
    String? providerId,
    required String category,
    String? cursor,
  }) => _run(
    cancellationToken: cancellationToken,
    script: script,
    providerId: providerId,
    operation: 'playlist.list',
    cursor: cursor,
    extra: {'category': category, 'pageSize': largePages ? 18 : 12},
  );

  Future<Map<String, dynamic>> playlistGet({
    PluginCancellationToken? cancellationToken,
    required String script,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    cancellationToken: cancellationToken,
    script: script,
    providerId: providerId,
    operation: 'playlist.detail',
    extra: {'pageSize': largePages ? 30 : 20},
    id: id,
    cursor: cursor,
  );

  Future<Map<String, dynamic>> chartTracks({
    PluginCancellationToken? cancellationToken,
    required String script,
    required String providerId,
    required String id,
    String? cursor,
  }) => _run(
    cancellationToken: cancellationToken,
    script: script,
    providerId: providerId,
    operation: 'rank.detail',
    extra: {'pageSize': largePages ? 30 : 20},
    id: id,
    cursor: cursor,
  );

  static void _validateItem(
    Object? item,
    PluginManifest manifest,
    String? providerId,
  ) {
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
    Song.parseIdentifiers(item['identifiers']);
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

  static void _validateDiscovery(
    Object? nodes,
    PluginManifest manifest,
    String? providerId, {
    bool root = false,
    int depth = 0,
  }) {
    if (nodes is! List || depth > 16) {
      throw const FormatException();
    }
    final groupIds = <String>{};
    for (final node in nodes) {
      if (node is! Map) throw const FormatException();
      final kind = node['kind'];
      if (kind == null) {
        if (node['id'] is! String ||
            (node['id'] as String).trim().isEmpty ||
            !groupIds.add(node['id'] as String) ||
            node['title'] is! String ||
            (node['title'] as String).trim().isEmpty) {
          throw const FormatException();
        }
        _validateDiscovery(
          node['children'],
          manifest,
          providerId,
          depth: depth + 1,
        );
        continue;
      }
      if (root ||
          !const ['song', 'playlist', 'rank'].contains(kind) ||
          node.containsKey('children')) {
        throw const FormatException();
      }
      _validateItem(node, manifest, providerId);
      final owner = manifest.providers.firstWhere(
        (p) => p.id == node['provider'],
      );
      if ((kind == 'playlist' &&
              !owner.capabilities.contains('playlist.detail')) ||
          (kind == 'rank' && !owner.capabilities.contains('rank.detail'))) {
        throw const FormatException();
      }
    }
  }

  Future<Map<String, dynamic>> _run({
    bool silent = false,
    required String script,
    required String? providerId,
    required String operation,
    String? query,
    String? type,
    String? id,
    String? quality,
    String? cursor,
    Map<String, dynamic> extra = const {},
    PluginCancellationToken? cancellationToken,
  }) async {
    if (cancellationToken?.isCancelled == true) {
      throw const PluginOperationCancelled();
    }
    final resolving = operation == 'music.resolve';
    final attempts = PluginAttempts(
      limit: resolving ? maxPlaybackAttempts : maxRequestAttempts,
    );
    if (resolving) cancellationToken?.resolveAttempts = attempts;
    Future<Map<String, dynamic>> send(Completer<void> stop) async {
      final (manifest, data) = await PluginEngine.invoke(
        script,
        operation,
        {
          'provider': ?providerId,
          'query': ?query,
          'type': ?type,
          'id': ?id,
          'cursor': ?cursor,
          ...extra,
          'quality': ?quality,
        },
        stop.future,
        attempts: attempts,
      );
      if (resolving && data['error'] is Map) {
        final code = (data['error'] as Map)['code'];
        const knownCodes = {
          'NOT_FOUND',
          'UNSUPPORTED',
          'AUTH_REQUIRED',
          'ENTITLEMENT_EXPIRED',
          'RATE_LIMITED',
          'REGION_UNAVAILABLE',
          'PERMISSION_DENIED',
        };
        attempts.record('插件返回:${knownCodes.contains(code) ? code : '其他错误'}');
      }
      if (data['error'] is Map && attempts.current < attempts.limit) {
        throw const HttpException('音源接口错误');
      }
      if (operation == 'music.resolve') {
        if (data['error'] is Map) return {'ok': false, 'error': data['error']};
        final stream = data['stream'];
        if (stream != null) {
          if (stream is! Map<String, dynamic>) {
            throw const PluginException('插件音频流声明无效');
          }
          if (stream['type'] == 'apple-hls') {
            final adamId = stream['adamId'];
            final keyUrl = stream['keyUrl'];
            final codec = stream['codec'];
            if (adamId is! String ||
                adamId.trim().isEmpty ||
                keyUrl is! String ||
                (codec != null && (codec is! String || codec.trim().isEmpty))) {
              throw const PluginException('插件音频流声明无效');
            }
            pluginUrl(keyUrl);
          } else if (!manifest.providers.any(
                (p) =>
                    p.id == providerId &&
                    p.capabilities.contains('audio.transform'),
              ) ||
              stream['contentLength'] is! int ||
              stream['contentLength'] <= 0 ||
              stream['contentType'] is! String ||
              !RegExp(r'^audio/[a-zA-Z0-9.+-]+$')
                  .hasMatch(stream['contentType']) ||
              stream['info'] is! Map<String, dynamic>) {
            throw const PluginException('插件音频流声明无效');
          }
        }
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
          'stream': ?stream,
        };
      }
      if (operation == 'audio.transform') {
        if (data['data'] is! String) throw const FormatException('音频处理结果无效');
        return data;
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
      if (operation == 'discover') {
        _validateDiscovery(data['sections'], manifest, providerId, root: true);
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
        _validateItem(item, manifest, providerId);
        if (operation == 'playlist.list' &&
            !manifest.providers.any(
              (p) =>
                  p.id == (item as Map)['provider'] &&
                  p.capabilities.contains('playlist.detail'),
            )) {
          throw const FormatException('歌单所属平台未声明详情能力');
        }
      }
      return data;
    }

    try {
      for (; ; attempts.current++) {
        if (cancellationToken?.isCancelled == true) {
          throw const PluginOperationCancelled();
        }
        final stop = Completer<void>();
        try {
          return await Future.any<Map<String, dynamic>>([
            send(stop),
            if (cancellationToken != null)
              cancellationToken.whenCancelled.then<Map<String, dynamic>>(
                (_) => throw const PluginOperationCancelled(),
              ),
          ]).timeout(const Duration(seconds: 15));
        } catch (error) {
          if (resolving && error is TimeoutException) {
            attempts.record('解析${attempts.current}:超时');
          }
          if (attempts.current >= attempts.limit ||
              !(isRequestFailure(error) ||
                  error is FormatException && error.message == '音源接口错误')) {
            rethrow;
          }
        } finally {
          stop.complete();
        }
        if (resolving) {
          await Future.any([
            Future<void>.delayed(playbackRetryDelay),
            if (cancellationToken != null) cancellationToken.whenCancelled,
          ]);
        }
      }
    } on PluginOperationCancelled {
      rethrow;
    } catch (error, stack) {
      final failure = _failure(error, stack, operation, providerId);
      if (!silent) report(failure);
      Error.throwWithStackTrace(failure, stack);
    }
  }
}

/// Reuses a single validated plugin Worker across chunked `audio.transform`
/// calls for one audio stream, avoiding per-chunk Worker cold starts.
class PluginAudioTransform {
  PluginAudioTransform._(this._script, this._providerId, this._info) {
    // Load the module while the player connects and requests its first range.
    _open().ignore();
  }

  final String _script;
  final String _providerId;
  final Map<String, dynamic> _info;
  Future<PluginSession>? _session;
  var _opening = PluginCancellationToken();

  Future<PluginSession> _open() => _session ??= PluginEngine.openSession(
    _script,
    cancelled: _opening.whenCancelled,
  );

  Future<void> _serial = Future.value();
  bool _closed = false;

  Future<List<int>> transform(
    int offset,
    List<int> bytes,
    PluginCancellationToken cancellationToken,
  ) {
    final completer = Completer<List<int>>();
    _serial = _serial.then((_) async {
      try {
        completer.complete(
          await _transformOne(offset, bytes, cancellationToken),
        );
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<List<int>> _transformOne(
    int offset,
    List<int> bytes,
    PluginCancellationToken cancellationToken,
  ) async {
    if (_closed || cancellationToken.isCancelled) {
      throw const PluginOperationCancelled();
    }
    final stop = Completer<void>();
    Future<List<int>> send() async {
      final session = await _open();
      if (_closed || stop.isCompleted) throw const PluginOperationCancelled();
      final data = await session.invoke('audio.transform', {
        'provider': _providerId,
        'info': _info,
        'offset': offset,
        'data': base64Encode(bytes),
      }, stop.future);
      if (data['data'] is! String) throw const FormatException('音频处理结果无效');
      final output = base64Decode(data['data'] as String);
      if (output.length != bytes.length) {
        throw const FormatException('音频处理器改变了数据长度');
      }
      return output;
    }

    try {
      return await Future.any<List<int>>([
        send(),
        cancellationToken.whenCancelled.then<List<int>>(
          (_) => throw const PluginOperationCancelled(),
        ),
      ]).timeout(const Duration(seconds: 15));
    } on PluginOperationCancelled {
      await _discardSession();
      rethrow;
    } catch (error, stack) {
      await _discardSession();
      if (_closed || cancellationToken.isCancelled) {
        throw const PluginOperationCancelled();
      }
      final failure = PluginRuntime._failure(
        error,
        stack,
        'audio.transform',
        _providerId,
      );
      PluginRuntime.report(failure);
      Error.throwWithStackTrace(failure, stack);
    } finally {
      stop.complete();
    }
  }

  Future<void> _discardSession() async {
    final session = _session;
    _session = null;
    if (session == null) return;
    _opening.cancel();
    _opening = PluginCancellationToken();
    late final PluginSession opened;
    try {
      opened = await session;
    } catch (_) {
      // Failed opens already release their worker.
      return;
    }
    await opened.close();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _discardSession();
  }
}
