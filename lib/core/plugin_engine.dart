import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'plugin_manifest.dart';
import 'plugin_webview.dart';
import 'source_download.dart';
import 'request_retry.dart';

// HTTP failures and plugin-level failures share the same three attempts.
class PluginAttempts {
  int current = 1;
}

class _IdleSession {
  _IdleSession(this.script, this.manifest, this.browser, this.client)
    : lastUsed = DateTime.now();

  final String script;
  final PluginManifest manifest;
  final PluginWebView browser;
  final HttpClient client;
  DateTime lastUsed;

  Future<void> dispose() async {
    client.close(force: true);
    await browser.close();
  }
}

class _CachedHttpResponse {
  _CachedHttpResponse(this.response, this.expiresAt, this.size);

  final Map<String, dynamic> response;
  final DateTime expiresAt;
  final int size;
}

/// A reusable Worker session bound to a single validated plugin script.
class PluginSession {
  PluginSession._(this.manifest, this._browser);

  final PluginManifest manifest;
  final PluginWebView _browser;
  bool _closed = false;

  bool get isClosed => _closed;

  Future<Map<String, dynamic>> invoke(
    String operation,
    Map<String, dynamic> params,
    Future<void> cancelled,
  ) async {
    if (_closed) throw const FormatException('WebView 已关闭');
    final (_, result) = await PluginEngine._invoke(
      manifest,
      _browser,
      operation,
      params,
      cancelled,
    );
    return result;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _browser.close();
  }
}

// Reuses warm JS Workers and keep-alive HTTP clients per script while isolating
// inspection and failing/cancelled calls. Only JSON crosses the native boundary.
class PluginEngine {
  static const int _maxIdleSessions = 2;
  static const Duration _idleSessionTtl = Duration(minutes: 5);
  static const int _maxHttpCacheEntries = 8;
  static const int _maxHttpCacheBytes = 4 * 1024 * 1024;
  static const Duration _maxHttpCacheTtl = Duration(minutes: 10);

  static final List<_IdleSession> _idleSessions = [];
  static final Map<String, _CachedHttpResponse> _httpCache = {};
  static final Map<String, Future<Map<String, dynamic>>> _inFlightPublicGets =
      {};
  static int _httpCacheBytes = 0;
  static bool _resetHooked = false;

  static void _ensureResetHook() {
    if (_resetHooked) return;
    _resetHooked = true;
    PluginWebView.addHostResetListener(clearIdleState);
  }

  /// Releases idle pooled Workers, keep-alive clients, and cached public GETs.
  static void clearIdleState() {
    final sessions = _idleSessions.toList();
    _idleSessions.clear();
    for (final session in sessions) {
      unawaited(session.dispose());
    }
    _httpCache.clear();
    _httpCacheBytes = 0;
    _inFlightPublicGets.clear();
  }

  static HttpClient _createSessionClient() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 25);

  static _IdleSession? _borrowSession(String script) {
    final now = DateTime.now();
    for (var i = _idleSessions.length - 1; i >= 0; i--) {
      final session = _idleSessions[i];
      if (!session.browser.isAlive ||
          now.difference(session.lastUsed) > _idleSessionTtl) {
        _idleSessions.removeAt(i);
        unawaited(session.dispose());
      }
    }
    for (var i = _idleSessions.length - 1; i >= 0; i--) {
      if (_idleSessions[i].script == script) {
        return _idleSessions.removeAt(i);
      }
    }
    // Switching scripts frees previous script's idle Workers immediately so
    // shared WebView worker slots stay available.
    if (_idleSessions.isNotEmpty) {
      final evicted = _idleSessions.toList();
      _idleSessions.clear();
      for (final session in evicted) {
        unawaited(session.dispose());
      }
    }
    return null;
  }

  static void _returnSession(_IdleSession session) {
    if (!session.browser.isAlive) {
      unawaited(session.dispose());
      return;
    }
    session.lastUsed = DateTime.now();
    _idleSessions.add(session);
    while (_idleSessions.length > _maxIdleSessions) {
      unawaited(_idleSessions.removeAt(0).dispose());
    }
  }

  // Pass the original file as data. Only the chosen adapter interprets it.
  static String bind(String adapter, String source) =>
      '$adapter\n;globalThis.__rengarSource = ${jsonEncode(source)};';

  static void _validateScript(String script) {
    if (script.contains('\u0000')) {
      throw const FormatException('插件文件无效');
    }
    final bytes = utf8.encode(script);
    if (bytes.length > maxSourceBytes) {
      throw const FormatException('插件文件无效');
    }
  }

  static Future<T> _run<T>(
    String script,
    FutureOr<T> Function(Map<String, dynamic>, PluginWebView) action, {
    Future<void>? cancelled,
  }) async {
    _ensureResetHook();
    _validateScript(script);
    final browser = createWebView();
    if (cancelled != null) {
      unawaited(cancelled.then((_) => browser.close()));
    }
    try {
      final meta = await browser.open(
        script,
        _workerSource,
        cancelled: cancelled,
      );
      return await action(meta, browser);
    } finally {
      await browser.close();
    }
  }

  /// Opens a reusable Worker session for repeated calls against the same script
  /// (e.g. chunked `audio.transform` during streaming playback or download).
  static Future<PluginSession> openSession(
    String script, {
    Future<void>? cancelled,
  }) async {
    _ensureResetHook();
    _validateScript(script);
    final browser = createWebView();
    try {
      final meta = await browser.open(
        script,
        _workerSource,
        cancelled: cancelled,
      );
      final manifest = _manifest(meta);
      return PluginSession._(manifest, browser);
    } catch (_) {
      await browser.close();
      rethrow;
    }
  }

  @visibleForTesting
  static PluginWebView Function() createWebView = PluginWebView.new;

  static Future<PluginManifest> inspect(String script) =>
      _run(script, (meta, _) => _manifest(meta));

  static Future<Uri?> inspectUpdateUrl(String script) =>
      _run(script, (meta, _) {
        final manifest = meta['manifest'];
        if (manifest is! Map) throw const FormatException('插件声明无效');
        return manifest['updateUrl'] == null
            ? null
            : pluginUrl(manifest['updateUrl']);
      });

  static Future<(PluginManifest, Map<String, dynamic>)> invoke(
    String script,
    String operation,
    Map<String, dynamic> params,
    Future<void> cancelled, {
    required PluginAttempts attempts,
  }) async {
    _ensureResetHook();
    _validateScript(script);
    var session = _borrowSession(script);
    var finished = false;
    var wasCancelled = false;
    unawaited(
      cancelled.then((_) {
        if (finished) return;
        wasCancelled = true;
        final current = session;
        if (current != null) unawaited(current.dispose());
      }),
    );
    if (session == null) {
      final browser = createWebView();
      final client = _createSessionClient();
      try {
        final meta = await browser.open(
          script,
          _workerSource,
          cancelled: cancelled,
        );
        final manifest = _manifest(meta);
        if (wasCancelled) {
          client.close(force: true);
          await browser.close();
          throw const FormatException('请求已中止');
        }
        session = _IdleSession(script, manifest, browser, client);
      } catch (_) {
        client.close(force: true);
        await browser.close();
        rethrow;
      }
    }
    try {
      final result = await _invoke(
        session.manifest,
        session.browser,
        operation,
        params,
        cancelled,
        sharedClient: session.client,
        attempts: attempts,
      );
      finished = true;
      if (wasCancelled) {
        unawaited(session.dispose());
        throw const FormatException('请求已中止');
      }
      _returnSession(session);
      return result;
    } catch (_) {
      finished = true;
      unawaited(session.dispose());
      rethrow;
    }
  }

  static Future<(PluginManifest, Map<String, dynamic>)> _invoke(
    PluginManifest manifest,
    PluginWebView browser,
    String operation,
    Map<String, dynamic> params,
    Future<void> cancelled, {
    HttpClient? sharedClient,
    PluginAttempts? attempts,
  }) async {
    final ownsClient = sharedClient == null;
    final client = sharedClient ?? _createSessionClient();
    final aggregateClients = <HttpClient>{};
    bool stopped = false;
    bool finished = false;
    void stop() {
      if (stopped || finished) return;
      stopped = true;
      client.close(force: true);
      for (final connection in aggregateClients) {
        connection.close(force: true);
      }
    }

    unawaited(cancelled.then((_) => stop()));
    try {
      final aggregate = !params.containsKey('provider');
      final provider = aggregate
          ? manifest.aggregate
          : manifest.providers
                .where((p) => p.id == params['provider'])
                .firstOrNull;
      if (provider == null || !provider.capabilities.contains(operation)) {
        throw const FormatException('平台未声明该能力');
      }
      SearchType? category;
      if (operation == 'search') {
        category = provider.searchTypes
            .where((t) => t.type == params['type'])
            .firstOrNull;
        if (category == null ||
            category.fromSongs ||
            (!category.paginated && params.containsKey('cursor'))) {
          throw const FormatException('搜索分类未声明或不支持分页');
        }
      }
      final method = PluginProvider.methods[operation]!;
      var state = await browser.send({
        'type': 'start',
        'name': method,
        'params': params,
      }, cancelled: cancelled);
      final requestTimeout = Duration(seconds: operation == 'search' ? 10 : 3);
      final firstAttempt = attempts?.current ?? 1;
      Future<Map<String, dynamic>?> request(Object? options) async {
        for (var attempt = firstAttempt; !stopped; attempt++) {
          if (attempts != null) {
            attempts.current = max(attempts.current, attempt);
          }
          final connection = aggregate ? _createSessionClient() : client;
          if (aggregate) aggregateClients.add(connection);
          try {
            final response = _request(
              connection,
              options,
              refresh: attempt > 1,
            );
            final reply = await (aggregate
                ? response.timeout(requestTimeout)
                : response);
            if ((reply['status'] as int) < 400 ||
                attempt == maxRequestAttempts) {
              return reply;
            }
          } on IOException {
            // Never expose host errors or credentials through diagnostics.
          } on FormatException {
            return null;
          } on TimeoutException {
            // Other platforms can still return data.
          } finally {
            if (aggregate) {
              aggregateClients.remove(connection);
              connection.close(force: true);
            }
          }
          if (attempt >= maxRequestAttempts) break;
        }
        return null;
      }

      var count = 0;
      final limit = aggregate ? 128 : 16;
      while (state['requests'] is List) {
        final requests = state['requests'] as List;
        count += requests.length;
        if (requests.isEmpty || count > limit || stopped) {
          throw const FormatException('插件超出请求限制');
        }
        final replies = await Future.wait(requests.map(request));
        if (stopped) throw const FormatException('请求已中止');
        state = await browser.send({
          'type': 'resume',
          'replies': replies,
        }, cancelled: cancelled);
      }
      if (state['failed'] == true) {
        throw FormatException(count > 0 ? '音源接口错误' : '插件脚本执行异常');
      }
      final result = state['result'];
      if (result is! Map<String, dynamic>) {
        throw const FormatException('插件方法未返回有效对象');
      }
      if (category?.paginated == false) {
        result.remove('nextCursor');
        result.remove('totalEstimate');
      }
      finished = true;
      return (manifest, result);
    } finally {
      finished = true;
      if (ownsClient || stopped) {
        client.close(force: true);
      }
      for (final connection in aggregateClients) {
        connection.close(force: true);
      }
      aggregateClients.clear();
    }
  }

  static PluginManifest _manifest(Map<String, dynamic> meta) {
    final manifest = PluginManifest.fromJson(meta['manifest']);
    if (manifest.isAdapter && meta['adapt'] != true) {
      throw const FormatException('适配器缺少 adapt 方法');
    }
    for (final provider in [...manifest.providers, ?manifest.aggregate]) {
      for (final action in provider.capabilities) {
        final method = PluginProvider.methods[action]!;
        if (meta['methods'] is! List ||
            !(meta['methods'] as List).contains(method)) {
          throw FormatException('插件缺少方法 $method');
        }
      }
    }
    return manifest;
  }

  static Future<Map<String, dynamic>> _request(
    HttpClient client,
    Object? options, {
    required bool refresh,
  }) async {
    if (options is! Map) throw const FormatException();
    final url = pluginUrl(options['url']);
    final method = options['method'] ?? 'GET';
    final headers = options['headers'] ?? {};
    final body = options['body'];
    final responseType = options['responseType'] ?? 'text';
    if (!const [
          'GET',
          'POST',
          'PUT',
          'PATCH',
          'DELETE',
          'HEAD',
        ].contains(method) ||
        headers is! Map ||
        !const ['text', 'base64'].contains(responseType) ||
        (body != null && body is! String)) {
      throw const FormatException();
    }

    for (final entry in headers.entries) {
      final name = entry.key as String;
      if (entry.value is! String ||
          !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(name) ||
          (entry.value as String).contains(RegExp(r'[\r\n]')) ||
          const [
            'host',
            'connection',
            'content-length',
            'transfer-encoding',
            'upgrade',
            'proxy-authorization',
          ].contains(name.toLowerCase())) {
        throw const FormatException();
      }
    }
    final publicCacheKey = _publicCacheKey(
      url,
      method as String,
      headers,
      body,
      responseType as String,
    );
    if (publicCacheKey != null) {
      final cached = refresh ? null : _readPublicCache(publicCacheKey);
      if (cached != null) return cached;
      final inFlight = refresh ? null : _inFlightPublicGets[publicCacheKey];
      if (inFlight != null) {
        try {
          return Map<String, dynamic>.from(await inFlight);
        } catch (_) {
          // If the shared request failed or was cancelled by another caller,
          // perform an independent request for this caller.
        }
      }
    }

    Future<Map<String, dynamic>> fetch() async {
      final request = await client.openUrl(method, url);
      request.followRedirects = false;
      for (final entry in headers.entries) {
        request.headers.set(entry.key as String, entry.value as String);
      }
      if (body is String) request.add(utf8.encode(body));
      final response = await request.close();
      final bytes = <int>[];
      final limit = responseType == 'base64'
          ? maxSourceBytes * 3 ~/ 4 - 1024
          : maxSourceBytes;
      await for (final chunk in response) {
        if (bytes.length + chunk.length > limit) {
          throw const FormatException();
        }
        bytes.addAll(chunk);
      }
      final responseHeaders = <String, String>{};
      response.headers.forEach(
        (name, values) => responseHeaders[name] = values.join(', '),
      );
      final result = <String, dynamic>{
        'status': response.statusCode,
        'headers': responseHeaders,
        'body': responseType == 'base64'
            ? base64Encode(bytes)
            : utf8.decode(bytes),
      };
      if (publicCacheKey != null) {
        final ttl = _publicCacheTtl(response.statusCode, responseHeaders);
        if (ttl != null) {
          _writePublicCache(publicCacheKey, result, bytes.length, ttl);
        }
      }
      return result;
    }

    if (publicCacheKey == null) return fetch();
    final pending = fetch();
    _inFlightPublicGets[publicCacheKey] = pending;
    try {
      return Map<String, dynamic>.from(await pending);
    } finally {
      if (identical(_inFlightPublicGets[publicCacheKey], pending)) {
        _inFlightPublicGets.remove(publicCacheKey);
      }
    }
  }

  static String? _publicCacheKey(
    Uri url,
    String method,
    Map headers,
    Object? body,
    String responseType,
  ) {
    if (method != 'GET' ||
        body != null ||
        responseType != 'text' ||
        url.scheme != 'https' ||
        const ['127.0.0.1', 'localhost', '::1'].contains(url.host)) {
      return null;
    }
    for (final key in headers.keys) {
      final lower = (key as String).toLowerCase();
      if (!const [
        'user-agent',
        'accept',
        'accept-language',
        'accept-encoding',
        'referer',
        'origin',
      ].contains(lower)) {
        return null;
      }
    }
    return url.toString();
  }

  static Duration? _publicCacheTtl(int status, Map<String, String> headers) {
    if (status != 200) return null;
    final vary = headers['vary'];
    if (vary != null) {
      final tokens = vary
          .split(',')
          .map((part) => part.trim().toLowerCase())
          .where((part) => part.isNotEmpty);
      if (tokens.any((part) => part != 'accept-encoding')) return null;
    }
    final cc = headers['cache-control']?.toLowerCase();
    if (cc == null ||
        !RegExp(r'\bpublic\b').hasMatch(cc) ||
        RegExp(r'\b(?:private|no-store|no-cache)\b').hasMatch(cc)) {
      return null;
    }
    final match = RegExp(r'\bmax-age=(\d+)\b').firstMatch(cc);
    if (match == null) return null;
    final seconds = int.tryParse(match[1]!);
    if (seconds == null || seconds <= 0) return null;
    return Duration(seconds: min(seconds, _maxHttpCacheTtl.inSeconds));
  }

  static Map<String, dynamic>? _readPublicCache(String key) {
    final entry = _httpCache[key];
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(DateTime.now())) {
      _httpCache.remove(key);
      _httpCacheBytes -= entry.size;
      return null;
    }
    return Map<String, dynamic>.from(entry.response);
  }

  static void _writePublicCache(
    String key,
    Map<String, dynamic> response,
    int size,
    Duration ttl,
  ) {
    if (size > _maxHttpCacheBytes) return;
    final previous = _httpCache.remove(key);
    if (previous != null) _httpCacheBytes -= previous.size;
    while (_httpCache.isNotEmpty &&
        (_httpCache.length >= _maxHttpCacheEntries ||
            _httpCacheBytes + size > _maxHttpCacheBytes)) {
      final oldestKey = _httpCache.keys.first;
      final oldest = _httpCache.remove(oldestKey)!;
      _httpCacheBytes -= oldest.size;
    }
    _httpCache[key] = _CachedHttpResponse(
      Map<String, dynamic>.unmodifiable(response),
      DateTime.now().add(ttl),
      size,
    );
    _httpCacheBytes += size;
  }

  static final String _workerSource =
      '''
self.onmessage = async ({ data: script }) => {
  try {
    // iOS 16 WebKit rejects blob module imports from a blob Worker.
    const url = ${Platform.isIOS}
      ? 'data:text/javascript;charset=utf-8,' + encodeURIComponent(script)
      : URL.createObjectURL(new Blob([script], { type: 'text/javascript' }));
    let __plugin;
    try {
      __plugin = (await import(url)).default;
    } finally {
      if (url.startsWith('blob:')) URL.revokeObjectURL(url);
    }
    const __queue = [];
    let __batchSize = 1;
    let __runId = 0;
    let __waiting = true;
    let __scheduled = false;
    if (typeof globalThis.__rengarSource === 'string') {
      if (__plugin.manifest.kind !== 'adapter') throw new Error();
      __plugin = __plugin.adapt(globalThis.__rengarSource);
      if (__plugin.manifest.kind === 'adapter') throw new Error();
    }
    let __state = {
      manifest: __plugin.manifest,
      adapt: typeof __plugin.adapt === 'function',
      methods: ${jsonEncode(PluginProvider.methods.values.toList())}.filter(name => typeof __plugin[name] === 'function')
    };
    const __poll = () => {
      if (__state !== null) return JSON.stringify(__state);
      if (__queue.length) return JSON.stringify({ requests: __queue.slice(0, __batchSize).map(p => p.options) });
      return '{}';
    };
    const __flush = () => {
      __scheduled = false;
      if (!__waiting) return;
      try {
        const value = __poll();
        if (value !== '{}') {
          __waiting = false;
          postMessage(value);
        }
      } catch (_) {
        __waiting = false;
        postMessage(null);
      }
    };
    const __schedule = typeof MessageChannel === 'function'
      ? (() => {
          const ch = new MessageChannel();
          ch.port1.onmessage = __flush;
          return () => ch.port2.postMessage(null);
        })()
      : () => setTimeout(__flush, 0);
    const __notify = () => {
      if (!__waiting || __scheduled) return;
      __scheduled = true;
      __schedule();
    };
    const __ctx = Object.freeze({
      request: options => new Promise((resolve, reject) => {
        __queue.push({ options, resolve, reject });
        __notify();
      })
    });
    const __start = (name, params) => {
      const run = ++__runId;
      __queue.length = 0;
      __state = null;
      __batchSize = Object.hasOwn(params, 'provider') ? 1 : 16;
      Promise.resolve().then(() => __plugin[name](__ctx, params)).then(
        result => {
          if (run === __runId) {
            __state = { result };
            __flush();
          }
        },
        () => {
          if (run === __runId) {
            __state = { failed: true };
            __flush();
          }
        }
      );
    };
    const __resumeBatch = replies => {
      for (const response of replies) {
        const pending = __queue.shift();
        if (!pending) break;
        if (response === null) pending.reject(new Error('Request failed'));
        else pending.resolve(response);
      }
    };
    self.onmessage = ({ data }) => {
      try {
        __waiting = true;
        if (data && data.type === 'start') {
          __start(data.name, data.params);
        } else if (data && data.type === 'resume') {
          __resumeBatch(data.replies);
        } else {
          throw new Error('Unknown command');
        }
        __notify();
      } catch (_) {
        __waiting = false;
        postMessage(null);
      }
    };
    __flush();
  } catch (_) {
    postMessage(null);
  }
};
''';
}
