import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/core/plugin_audio_transform.dart';
import 'package:rengar_music/core/plugin_stream.dart';

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class CeruOperationCancelled implements Exception {
  const CeruOperationCancelled();
}

class CeruPluginException extends FormatException {
  const CeruPluginException(super.message);
}

class _CeruNetworkException implements Exception {
  const _CeruNetworkException(this.message);
  final String message;
}

@visibleForTesting
void writeCeruRequestBody(HttpClientRequest request, String body) {
  if (request.headers.contentType?.charset == null) {
    request.add(utf8.encode(body));
  } else {
    request.write(body);
  }
}

class CeruCancellationToken {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }
}

/// Each operation runs in a separate headless WebView.
class CeruRuntime {
  const CeruRuntime({this.testResponse});

  static _CeruWebViewOperation? _prepared;

  @visibleForTesting
  static bool get debugHasPreparedWebView => _prepared != null;

  /// Prepare a single blank WebView without running a plugin or using network.
  static Future<void> prewarm() async {
    if (_prepared != null) return;
    final worker = _CeruWebViewOperation();
    _prepared = worker;
    try {
      await worker.prepare().timeout(const Duration(seconds: 20));
    } catch (error, stack) {
      if (identical(_prepared, worker)) {
        _prepared = null;
        await worker.dispose();
      }
      DiagnosticLog.instance.record('音源运行时预热失败', error, stack: stack);
    }
  }

  /// Release the unused startup instance when the app root is disposed.
  static Future<void> disposePrewarmed() async {
    final worker = _prepared;
    _prepared = null;
    await worker?.dispose();
  }

  static final _errors = StreamController<String>.broadcast(sync: true);
  static Stream<String> get errors => _errors.stream;

  // Deterministic offline testing only; production uses the default null value.
  final Map<String, dynamic>? testResponse;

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
    argument: query,
    quality: cursor,
  );

  Future<Map<String, dynamic>> searchPlaylists({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlistSearch',
    argument: query,
    quality: cursor,
  );

  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? quality,
    bool supportsStream = false,
    CeruCancellationToken? cancellationToken,
  }) async {
    final result = await _run(
      script: script,
      providerId: providerId,
      operation: 'resolve',
      argument: resource,
      quality: quality,
      cancellationToken: cancellationToken,
    );
    if (!supportsStream && result['stream'] != null) {
      throw const CeruPluginException('该操作不支持音频流处理');
    }
    return result;
  }

  static bool _supportedStream(Object? value) =>
      value is Map &&
      value['seekable'] == true &&
      value['transform'] is String &&
      (value['transform'] as String).isNotEmpty &&
      value['contentLength'] is int &&
      (value['contentLength'] as int) > 0 &&
      value['contentType'] is String &&
      !RegExp(r'[\r\n]').hasMatch(value['contentType']) &&
      (value['info'] == null || value['info'] is Map);

  PluginStream playbackStream(
    Map stream,
    String script,
    Uri uri,
    Map<String, String> headers,
  ) {
    if (!_supportedStream(stream)) throw const CeruPluginException('音频流处理信息无效');
    return PluginStream(
      uri: uri,
      headers: headers,
      length: stream['contentLength'],
      contentType: stream['contentType'],
      openTransform: (offset) async {
        final worker = _CeruWebViewOperation();
        try {
          final message = await worker
              .run(
                polyfills: await rootBundle.loadString(
                  'assets/ceru/polyfills.js',
                ),
                host: await rootBundle.loadString('assets/ceru/host.js'),
                script: script,
                providerId: stream['transform'],
                operation: 'openTransform',
                argument: {'offset': offset, 'info': stream['info'] ?? {}},
              )
              .timeout(const Duration(seconds: 20));
          if (message is! Map || message['ok'] != true) {
            throw const CeruPluginException('无法启动音频处理器');
          }
          return _CeruTransform(worker);
        } catch (_) {
          await worker.dispose();
          rethrow;
        }
      },
    );
  }

  Future<Map<String, dynamic>> checkUpdate({required String script}) => _run(
    script: script,
    providerId: '',
    operation: 'checkUpdate',
    argument: '',
  );

  Future<List<int>> downloadUpdate(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final response = await _fetch(
        client,
        {'url': url, 'method': 'GET'},
        maxBytes: 4 * 1024 * 1024,
        allowMalformed: false,
      );
      if (response['status'] != 200) throw const FormatException('音源更新下载失败');
      return utf8.encode(response['body'] as String);
    } catch (error) {
      final message = switch (error) {
        _CeruNetworkException(:final message) => message,
        FormatException(:final message) => message.toString(),
        TimeoutException() => '音源更新下载超时，请检查网络后重试',
        SocketException() ||
        HttpException() ||
        HandshakeException() => '音源更新下载失败，请检查网络后重试',
        _ => '音源更新下载失败，请稍后重试',
      };
      _errors.add(message);
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'lyrics',
    argument: resource,
  );

  Future<Map<String, dynamic>> playlistCategories({
    required String script,
    required String providerId,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlistCategories',
    argument: '',
  );

  Future<Map<String, dynamic>> playlistList({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlistList',
    argument: resource,
    quality: cursor,
  );

  Future<Map<String, dynamic>> playlistGet({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'playlistGet',
    argument: resource,
    quality: cursor,
  );

  Future<Map<String, dynamic>> chartList({
    required String script,
    required String providerId,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'chartList',
    argument: '',
  );

  Future<Map<String, dynamic>> chartTracks({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
    String? cursor,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'chartTracks',
    argument: resource,
    quality: cursor,
  );

  Future<Map<String, dynamic>> _run({
    required String script,
    required String providerId,
    required String operation,
    required Object argument,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    try {
      return await _runOperation(
        script: script,
        providerId: providerId,
        operation: operation,
        argument: argument,
        quality: quality,
        cancellationToken: cancellationToken,
      );
    } on CeruOperationCancelled {
      rethrow;
    } catch (error, stack) {
      DiagnosticLog.instance.record(
        '音源调用失败',
        error,
        stack: stack,
        context: '操作: $operation; 音源: $providerId; 音质: ${quality ?? "未知"}',
      );
      final failure = error is CeruPluginException
          ? error
          : const CeruPluginException('插件调用失败，请稍后重试');
      _errors.add(failure.message);
      throw failure;
    }
  }

  Future<Map<String, dynamic>> _runOperation({
    required String script,
    required String providerId,
    required String operation,
    required Object argument,
    String? quality,
    CeruCancellationToken? cancellationToken,
  }) async {
    final polyfills = await rootBundle.loadString('assets/ceru/polyfills.js');
    final host = await rootBundle.loadString('assets/ceru/host.js');
    if (cancellationToken?.isCancelled ?? false) {
      throw const CeruOperationCancelled();
    }
    final worker = _prepared ?? _CeruWebViewOperation();
    _prepared = null;
    worker.testResponse = testResponse;
    try {
      final pending = worker.run(
        polyfills: polyfills,
        host: host,
        script: script,
        providerId: providerId,
        argument: argument,
        operation: operation,
        quality: quality,
      );
      final message =
          await (cancellationToken == null
                  ? pending
                  : Future.any([
                      pending,
                      cancellationToken.whenCancelled.then<Object?>(
                        (_) => throw const CeruOperationCancelled(),
                      ),
                    ]))
              .timeout(const Duration(seconds: 45));
      if (message is! Map ||
          message['ok'] != true ||
          message['result'] is! Map) {
        final stage = message is Map && message['stage'] is String
            ? (message['stage'] as String)
                  .replaceAll(RegExp(r'[\r\n]'), ' ')
                  .trim()
            : '';
        throw CeruPluginException(
          message is Map && message['error'] is String
              ? message['error'] as String
              : '插件调用失败，请稍后重试${stage.isEmpty ? '' : '（$stage）'}',
        );
      }
      final result = Map<String, dynamic>.from(message['result'] as Map);
      if (result['__ceruError'] is String) {
        final message = (result['__ceruError'] as String).trim();
        throw CeruPluginException(message.isEmpty ? '插件调用失败' : message);
      }
      if (const {
            'search',
            'playlistSearch',
            'playlistCategories',
            'playlistList',
            'playlistGet',
            'chartList',
            'chartTracks',
          }.contains(operation) &&
          result['items'] is! List) {
        throw const CeruPluginException('插件返回的数据无效');
      }
      if (operation == 'resolve' &&
          result['ok'] == true &&
          result['stream'] != null &&
          !_supportedStream(result['stream'])) {
        throw const CeruPluginException('该音源需要音频流处理，当前版本暂不支持');
      }
      if (operation == 'resolve' && result['ok'] == false) {
        final fault = result['error'];
        final code = fault is Map ? fault['code'] : null;
        _errors.add(switch (code) {
          'AUTH_REQUIRED' || 'ENTITLEMENT_EXPIRED' => '音源需要登录或播放权益已过期',
          'RATE_LIMITED' => '音源请求过于频繁，请稍后重试',
          'NOT_FOUND' || 'REGION_UNAVAILABLE' => '歌曲不存在或当前地区无法播放',
          'UNSUPPORTED' => '音源不支持播放这首歌曲',
          'PERMISSION_DENIED' => '音源没有播放所需的权限',
          _ =>
            fault is Map && fault['message'] is String
                ? fault['message'] as String
                : '获取播放地址失败，请检查音源或网络后重试',
        });
      }
      if (operation == 'checkUpdate' && result['failed'] == true) {
        _errors.add('检查音源更新失败，请稍后重试');
      }
      return result;
    } finally {
      await worker.dispose();
    }
  }
}

/// Android's WebView incognito option clears cookies for every WebView.
@visibleForTesting
InAppWebViewSettings ceruWebViewSettings(TargetPlatform platform) =>
    InAppWebViewSettings(
      javaScriptEnabled: true,
      incognito: platform != TargetPlatform.android,
      cacheEnabled: false,
      domStorageEnabled: false,
      useShouldOverrideUrlLoading: true,
      supportMultipleWindows: false,
      allowFileAccess: false,
      allowContentAccess: false,
    );

class _CeruWebViewOperation {
  _CeruWebViewOperation();

  Map<String, dynamic>? testResponse;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  final _result = Completer<Object?>();
  final _waitingRequests = Queue<Completer<void>>();
  HeadlessInAppWebView? _webView;
  final _ready = Completer<InAppWebViewController?>();
  Future<void>? _preparing;
  int _activeRequests = 0;
  bool _disposed = false;

  Future<Object?> run({
    required String polyfills,
    required String host,
    required String script,
    required String providerId,
    required Object argument,
    required String operation,
    String? quality,
  }) async {
    final provider = jsonEncode(providerId);
    final value = jsonEncode(argument);
    final extra = jsonEncode(quality);
    final invocation = switch (operation) {
      'checkUpdate' => '__checkUpdate()',
      'search' => '__search($provider, $value, $extra)',
      'playlistSearch' => '__playlistSearch($provider, $value, $extra)',
      'openTransform' => '__openAudioTransform($provider, $value)',
      'resolve' => '__resolve($provider, $value, $extra)',
      'lyrics' => '__lyrics($provider, $value)',
      'playlistCategories' => '__playlistCategories($provider)',
      'playlistList' => '__playlistList($provider, $value, $extra)',
      'playlistGet' => '__playlistGet($provider, $value, $extra)',
      'chartList' => '__chartList($provider)',
      'chartTracks' => '__chartTracks($provider, $value, $extra)',
      _ => throw const FormatException('不支持的插件操作'),
    };
    final source =
        '''
(async () => {
  let stage = 'polyfills';
  try {
    globalThis.sendMessage = (name, payload) => window.flutter_inappwebview.callHandler(name, JSON.parse(payload));
    (0, eval)(${jsonEncode(polyfills)});
    stage = 'host';
    (0, eval)(${jsonEncode(host)});
    stage = 'plugin';
    (0, eval)(${jsonEncode(script)});
    stage = 'activate';
    await __startPlugin(${operation == 'checkUpdate'});
    stage = ${jsonEncode(operation)};
    const result = await $invocation;
    await window.flutter_inappwebview.callHandler('ceruResult', {ok:true, result});
  } catch (error) {
    await window.flutter_inappwebview.callHandler('ceruResult', {
      ok:false, stage, error: String(error && error.message || error || '插件调用失败').slice(0, 200)
    });
  }
})();
''';
    await prepare();
    if (_disposed) throw const CeruOperationCancelled();
    final controller = await _ready.future;
    if (controller == null || _disposed) throw const CeruOperationCancelled();
    await controller.evaluateJavascript(source: source);
    return _result.future;
  }

  Future<void> prepare() => _preparing ??= _prepare();

  Future<void> _prepare() async {
    var started = false;
    _webView = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(
        data: '''<!doctype html><html><head>
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' 'wasm-unsafe-eval'; connect-src 'none'; img-src 'none'; media-src 'none'; frame-src 'none'; object-src 'none'; form-action 'none'; base-uri 'none'">
</head><body></body></html>''',
      ),
      initialSettings: ceruWebViewSettings(defaultTargetPlatform),
      shouldOverrideUrlLoading: (controller, action) async {
        return !started && action.request.url.toString() == 'about:blank'
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      },
      onWebViewCreated: (controller) {
        controller.addJavaScriptHandler(
          handlerName: 'ceruHttp',
          callback: (args) => _http(args),
        );
        controller.addJavaScriptHandler(
          handlerName: 'ceruResult',
          callback: (args) {
            if (!_result.isCompleted && args.isNotEmpty) {
              _result.complete(args[0]);
            }
          },
        );
      },
      onLoadStop: (controller, url) {
        if (started || _disposed) return;
        started = true;
        if (!_ready.isCompleted) _ready.complete(controller);
      },
    );
    await _webView!.run();
    // Some platform implementations ignore dispose() until run() completes.
    if (_disposed) {
      await _webView!.dispose();
      throw const CeruOperationCancelled();
    }
    await _ready.future;
  }

  Future<Map<String, dynamic>> _http(List<dynamic> args) async {
    try {
      if (_disposed || args.isEmpty || args.first is! Map) {
        return {'error': '网络请求无效'};
      }
      if (_activeRequests >= 8) {
        if (_waitingRequests.length >= 64) return {'error': '网络请求过多'};
        final ready = Completer<void>();
        _waitingRequests.addLast(ready);
        await ready.future;
      } else {
        _activeRequests++;
      }
      try {
        if (_disposed) return {'error': '请求已取消'};
        if (testResponse != null) {
          await Future<void>.delayed(Duration.zero);
          return testResponse!;
        }
        return await _fetch(
          _client,
          Map<String, dynamic>.from(args.first as Map),
        );
      } finally {
        if (_waitingRequests.isEmpty) {
          _activeRequests--;
        } else {
          _waitingRequests.removeFirst().complete();
        }
      }
    } on _CeruNetworkException catch (error) {
      return {'error': error.message};
    } on HandshakeException {
      return {'error': 'HTTPS 安全连接失败，请检查证书或网络代理'};
    } on TimeoutException {
      return {'error': '网络请求超时，请检查网络连接'};
    } on SocketException {
      return {'error': '无法连接音源服务器，请检查网络或代理'};
    } on HttpException {
      return {'error': '音源服务器连接中断或响应异常'};
    } catch (error) {
      return {'error': '网络请求失败 [诊断2：请求桥接，${error.runtimeType}]'};
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (!_ready.isCompleted) _ready.complete(null);
    _client.close(force: true);
    while (_waitingRequests.isNotEmpty) {
      _waitingRequests.removeFirst().complete();
    }
    await _webView?.dispose();
  }
}

class _CeruTransform implements PluginAudioTransform {
  _CeruTransform(this.worker);
  final _CeruWebViewOperation worker;

  Future<List<int>> _chunk(String? input) async {
    final controller = await worker._ready.future;
    final result = await controller!
        .callAsyncJavaScript(
          functionBody: 'return await __audioChunk(input);',
          arguments: {'input': input},
        )
        .timeout(const Duration(seconds: 20));
    if (result?.value is! String) throw const CeruPluginException('音频分段处理失败');
    return base64Decode(result!.value as String);
  }

  @override
  Future<List<int>> transform(List<int> bytes) => _chunk(base64Encode(bytes));

  @override
  Future<List<int>> finish() => _chunk(null);

  @override
  Future<void> close() async {
    try {
      final controller = await worker._ready.future;
      await controller
          ?.callAsyncJavaScript(
            functionBody: 'await __audioTransform.close?.();',
          )
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // The range may have been cancelled during playback.
    } finally {
      await worker.dispose();
    }
  }
}

Future<Map<String, dynamic>> _fetch(
  HttpClient client,
  Map<String, dynamic> input, {
  int maxBytes = 2 * 1024 * 1024,
  bool allowMalformed = true,
}) async {
  var stage = '准备请求';
  try {
    return await _fetchWithStages(
      client,
      input,
      maxBytes: maxBytes,
      allowMalformed: allowMalformed,
      setStage: (value) => stage = value,
    );
  } on _CeruNetworkException {
    rethrow;
  } on HandshakeException {
    rethrow;
  } on TimeoutException {
    rethrow;
  } on SocketException {
    rethrow;
  } on HttpException {
    rethrow;
  } catch (error) {
    throw _CeruNetworkException('网络请求失败 [诊断2：$stage，${error.runtimeType}]');
  }
}

Future<Map<String, dynamic>> _fetchWithStages(
  HttpClient client,
  Map<String, dynamic> input, {
  required int maxBytes,
  required bool allowMalformed,
  required void Function(String) setStage,
}) async {
  var url = Uri.parse(input['url'] as String);
  final originalHost = url.host;
  var method = (input['method'] as String? ?? 'GET').toUpperCase();
  if (!['GET', 'POST'].contains(method)) {
    throw const FormatException('Unsupported method');
  }
  for (var redirect = 0; redirect <= 4; redirect++) {
    setStage('检查地址');
    _checkAddress(url);
    setStage('建立连接');
    final request = await client
        .openUrl(method, url)
        .timeout(const Duration(seconds: 12));
    request.followRedirects = false;
    setStage('设置请求头');
    final requestHeaders = input['headers'];
    if (requestHeaders is Map && url.host == originalHost && redirect == 0) {
      for (final entry in requestHeaders.entries) {
        final key = entry.key.toString();
        if (!RegExp(
          r'^(host|connection|content-length|transfer-encoding|proxy-.*|upgrade)$',
          caseSensitive: false,
        ).hasMatch(key)) {
          request.headers.set(key, entry.value.toString());
        }
      }
    }
    setStage('发送请求');
    if (method == 'POST' && input['body'] != null) {
      writeCeruRequestBody(request, input['body'].toString());
    }
    final response = await request.close().timeout(
      Duration(
        milliseconds: (input['timeoutMs'] as num? ?? 15000).toInt().clamp(
          1000,
          20000,
        ),
      ),
    );
    if (response.isRedirect && response.headers.value('location') != null) {
      setStage('处理重定向');
      url = url.resolve(response.headers.value('location')!);
      await response.drain<void>();
      method = 'GET';
      continue;
    }
    final data = BytesBuilder(copy: false);
    setStage('读取响应');
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      data.add(chunk);
      if (data.length > maxBytes) {
        throw const FormatException('Response too large');
      }
    }
    final headers = <String, String>{};
    response.headers.forEach(
      (name, values) => headers[name.toLowerCase()] = values.join(', '),
    );
    setStage('解析响应');
    return {
      'status': response.statusCode,
      'headers': headers,
      'body': input['binary'] == true
          ? base64Encode(data.takeBytes())
          : utf8.decode(data.takeBytes(), allowMalformed: allowMalformed),
      'url': url.toString(),
    };
  }
  throw const FormatException('Too many redirects');
}

void _checkAddress(Uri uri) {
  if ((uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const _CeruNetworkException('音源请求地址不受支持');
  }
}
