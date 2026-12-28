import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'plugin_manifest.dart';
import 'plugin_webview.dart';
import 'source_download.dart';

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

// A fresh JS Worker per invocation (or per reusable audio transform stream).
// Only JSON crosses the native boundary.
class PluginEngine {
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
    Future<void> cancelled,
  ) => _run(
    script,
    (meta, browser) =>
        _invoke(_manifest(meta), browser, operation, params, cancelled),
    cancelled: cancelled,
  );

  static Future<(PluginManifest, Map<String, dynamic>)> _invoke(
    PluginManifest manifest,
    PluginWebView browser,
    String operation,
    Map<String, dynamic> params,
    Future<void> cancelled,
  ) async {
    final client = HttpClient();
    final aggregateClients = <HttpClient>{};
    bool stopped = false;
    void stop() {
      if (stopped) return;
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
      var state = await browser.send(
        {'type': 'start', 'name': method, 'params': params},
        cancelled: cancelled,
      );
      final requestTimeout = Duration(seconds: operation == 'search' ? 10 : 3);
      Future<Map<String, dynamic>?> request(Object? options) async {
        final connection = aggregate ? HttpClient() : client;
        if (aggregate) aggregateClients.add(connection);
        try {
          final response = _request(connection, options);
          return await (aggregate
              ? response.timeout(requestTimeout)
              : response);
        } on IOException {
          // Never expose host errors or credentials through diagnostics.
        } on FormatException {
          // The plugin may handle a rejected request.
        } on TimeoutException {
          // Other platforms can still return data.
        } finally {
          if (aggregate) {
            aggregateClients.remove(connection);
            connection.close(force: true);
          }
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
        state = await browser.send(
          {'type': 'resume', 'replies': replies},
          cancelled: cancelled,
        );
      }
      final result = state['result'];
      if (result is! Map<String, dynamic>) {
        throw const FormatException('插件方法未返回有效对象');
      }
      if (category?.paginated == false) {
        result.remove('nextCursor');
        result.remove('totalEstimate');
      }
      return (manifest, result);
    } finally {
      stop();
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
    Object? options,
  ) async {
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
    final request = await client.openUrl(method as String, url);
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
    return {
      'status': response.statusCode,
      'headers': responseHeaders,
      'body': responseType == 'base64'
          ? base64Encode(bytes)
          : utf8.decode(bytes),
    };
  }

  static final String _workerSource =
      '''
self.onmessage = async ({ data: script }) => {
  try {
    const url = URL.createObjectURL(new Blob([script], { type: 'text/javascript' }));
    let __plugin;
    try {
      __plugin = (await import(url)).default;
    } finally {
      URL.revokeObjectURL(url);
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
            __notify();
          }
        },
        () => {
          if (run === __runId) {
            __state = { failed: true };
            __notify();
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
