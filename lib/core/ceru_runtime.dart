import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:quickjs_engine/quickjs_engine.dart';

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

/// A separate isolate per operation: plugin state and secrets stay local to the operation.
class CeruRuntime {
  const CeruRuntime({this.testResponse});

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
    CeruCancellationToken? cancellationToken,
  }) => _run(
    script: script,
    providerId: providerId,
    operation: 'resolve',
    argument: resource,
    quality: quality,
    cancellationToken: cancellationToken,
  );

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
    } catch (error) {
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
    final port = ReceivePort();
    final isolate = await Isolate.spawn(_worker, [
      port.sendPort,
      polyfills,
      host,
      script,
      providerId,
      argument,
      testResponse,
      operation,
      quality,
    ]);
    try {
      final message =
          await (cancellationToken == null
                  ? port.first
                  : Future.any([
                      port.first,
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
      isolate.kill(priority: Isolate.immediate);
      port.close();
    }
  }
}

Future<void> _worker(List<dynamic> input) async {
  final SendPort send = input[0] as SendPort;
  JavascriptRuntime? runtime;
  var stage = 'create';
  var activeRequests = 0;
  final waitingRequests = Queue<Completer<void>>();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    runtime = getJavascriptRuntime(
      xhr: false,
      // The bundled browserify polyfills need more stack on mobile platforms.
      extraArgs: {
        'stackSize':
            (Platform.isMacOS || Platform.isIOS || Platform.isAndroid
                ? 2 * 1024
                : 512) * 1024,
      },
    );
    runtime.onMessage('ceruRandom', (args) {
      final count = (args['count'] as num).toInt().clamp(0, 65536);
      final random = Random.secure();
      return List<int>.generate(count, (_) => random.nextInt(256));
    });
    runtime.onMessage('ceruHttp', (args) async {
      try {
        if (activeRequests >= 8) {
          if (waitingRequests.length >= 64) return {'error': '网络请求过多'};
          final ready = Completer<void>();
          waitingRequests.addLast(ready);
          await ready.future;
        } else {
          activeRequests++;
        }
        try {
          if (input[6] != null) {
            // Yield so tests also exercise concurrent requests and the queue.
            await Future<void>.delayed(Duration.zero);
            return input[6];
          }
          return await _fetch(client, Map<String, dynamic>.from(args as Map));
        } finally {
          if (waitingRequests.isEmpty) {
            activeRequests--;
          } else {
            waitingRequests.removeFirst().complete();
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
    });
    void evaluate(String code) {
      final value = runtime!.evaluate(code);
      if (value.isError) {
        final message = value.stringResult
            .split(RegExp(r'[\r\n]'))
            .first
            .trim();
        throw FormatException(
          (stage == 'polyfills' || stage == 'plugin') && message.isNotEmpty
              ? message
              : '插件初始化失败',
        );
      }
    }

    evaluate(
      "globalThis.crypto = {getRandomValues: function(a) { const r=sendMessage('ceruRandom', JSON.stringify({count:a.length})); for(let i=0;i<a.length;i++) a[i]=r[i]; return a; }}; globalThis.window=globalThis;",
    );
    stage = 'polyfills';
    evaluate(input[1] as String);
    stage = 'host';
    evaluate(input[2] as String);
    stage = 'plugin';
    evaluate(input[3] as String);
    stage = 'activate';
    final started = runtime.evaluate(
      input[7] == 'checkUpdate' ? '__startPlugin(true)' : '__startPlugin()',
    );
    final ready = await runtime.handlePromise(
      started,
      timeout: const Duration(seconds: 20),
    );
    if (ready.isError) throw const FormatException('插件初始化失败');
    final argument = jsonEncode(input[5]);
    final provider = jsonEncode(input[4]);
    final operation = input[7] as String;
    stage = operation;
    final invocation = switch (operation) {
      'checkUpdate' => '__checkUpdate()',
      'search' => '__search($provider, $argument, ${jsonEncode(input[8])})',
      'playlistSearch' =>
        '__playlistSearch($provider, $argument, ${jsonEncode(input[8])})',
      'resolve' => '__resolve($provider, $argument, ${jsonEncode(input[8])})',
      'lyrics' => '__lyrics($provider, $argument)',
      'playlistCategories' => '__playlistCategories($provider)',
      'playlistList' =>
        '__playlistList($provider, $argument, ${jsonEncode(input[8])})',
      'playlistGet' =>
        '__playlistGet($provider, $argument, ${jsonEncode(input[8])})',
      'chartList' => '__chartList($provider)',
      'chartTracks' =>
        '__chartTracks($provider, $argument, ${jsonEncode(input[8])})',
      _ => throw const FormatException('不支持的插件操作'),
    };
    final pending = runtime.evaluate(
      '(async () => { try { return JSON.stringify(await $invocation); } catch (error) { return JSON.stringify({__ceruError: String(error && error.message || error || "插件调用失败").slice(0, 200)}); } })()',
    );
    final result = await runtime.handlePromise(
      pending,
      timeout: const Duration(seconds: 30),
    );
    if (result.isError) throw const FormatException('插件调用失败');
    final firstDecode = jsonDecode(result.stringResult);
    final decoded = firstDecode is String
        ? jsonDecode(firstDecode)
        : firstDecode;
    if (decoded is! Map) throw const FormatException('插件结果无效');
    send.send({'ok': true, 'result': decoded});
  } catch (error) {
    final detail =
        (stage == 'polyfills' || stage == 'plugin') && error is FormatException
        ? error.message.split(RegExp(r'[\r\n]')).first.trim()
        : error.runtimeType.toString();
    final diagnostic = detail.length <= 160
        ? detail
        : '${detail.substring(0, 157)}...';
    send.send({'ok': false, 'stage': '$stage: $diagnostic'});
  } finally {
    client.close(force: true);
    runtime?.dispose();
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
    await _checkAddress(url);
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
      'body': utf8.decode(data.takeBytes(), allowMalformed: allowMalformed),
      'url': url.toString(),
    };
  }
  throw const FormatException('Too many redirects');
}

Future<void> _checkAddress(Uri uri) async {
  if ((uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.host.toLowerCase() == 'localhost' ||
      uri.host.endsWith('.local')) {
    throw const _CeruNetworkException('音源请求地址不受支持');
  }
  List<InternetAddress> addresses;
  try {
    addresses = await InternetAddress.lookup(uri.host)
        .timeout(const Duration(seconds: 5));
  } on SocketException {
    throw const _CeruNetworkException('音源域名解析失败，请检查 DNS 或网络');
  } on TimeoutException {
    throw const _CeruNetworkException('音源域名解析超时，请检查 DNS 或网络');
  }
  if (addresses.isEmpty || addresses.any(_isPrivate)) {
    throw const _CeruNetworkException('音源地址解析为空或包含内网地址，请检查 DNS 或代理');
  }
}

bool _isPrivate(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return true;
  }
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return bytes[0] == 0 ||
        bytes[0] == 10 ||
        bytes[0] == 127 ||
        bytes[0] >= 224 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168) ||
        (bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127);
  }
  return (bytes[0] & 0xfe) == 0xfc ||
      address.address == '::' ||
      address.address.toLowerCase().startsWith('::ffff:');
}
