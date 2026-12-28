import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'plugin_manifest.dart';
import 'source_download.dart';

@Native<Pointer<Void> Function(Pointer<Utf8>)>(symbol: 'rengar_open')
external Pointer<Void> _open(Pointer<Utf8> source);
@Native<Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>)>(
  symbol: 'rengar_step',
)
external Pointer<Utf8> _step(Pointer<Void> engine, Pointer<Utf8> command);
@Native<Void Function(Pointer<Void>)>(symbol: 'rengar_close')
external void _close(Pointer<Void> engine);

// A fresh JS realm per invocation. Only JSON crosses the native boundary.
class PluginEngine {
  // Pass the original file as data. Only the chosen adapter interprets it.
  static String bind(String adapter, String source) =>
      '$adapter\n;globalThis.__rengarSource = ${jsonEncode(source)};';

  static Future<PluginManifest> inspect(String script) => Isolate.run(() {
    final engine = PluginEngine._(script);
    try {
      return engine.manifest;
    } finally {
      _close(engine._handle);
    }
  });

  static Future<Uri?> inspectUpdateUrl(String script) => Isolate.run(() {
    final engine = PluginEngine._(script);
    try {
      final meta = engine._eval(_bootstrap);
      final manifest = meta['manifest'];
      if (manifest is! Map) throw const FormatException('插件声明无效');
      return manifest['updateUrl'] == null
          ? null
          : pluginUrl(manifest['updateUrl']);
    } finally {
      _close(engine._handle);
    }
  });

  static Future<(PluginManifest, Map<String, dynamic>)> invoke(
    String script,
    String operation,
    Map<String, dynamic> params,
    SendPort cancelPort,
  ) => Isolate.run(() => _invoke(script, operation, params, cancelPort));

  static Future<(PluginManifest, Map<String, dynamic>)> _invoke(
    String script,
    String operation,
    Map<String, dynamic> params,
    SendPort cancelPort,
  ) async {
    final client = HttpClient();
    final aggregateClients = <HttpClient>{};
    final cancel = ReceivePort();
    cancelPort.send(cancel.sendPort);
    bool stopped = false;
    void stop() {
      stopped = true;
      client.close(force: true);
      for (final connection in aggregateClients) {
        connection.close(force: true);
      }
    }

    cancel.listen((_) => stop());
    final timeout = Timer(const Duration(seconds: 15), stop);
    PluginEngine? engine;
    try {
      engine = PluginEngine._(script);
      final manifest = engine.manifest;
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
      var state = engine._eval('__start("$method",${jsonEncode(params)})');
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
        if (count > limit || stopped) throw const FormatException('插件超出请求限制');
        final replies = await Future.wait(requests.map(request));
        if (stopped) throw const FormatException('请求已中止');
        for (final reply in replies) {
          state = engine._eval('__resume(${jsonEncode(reply)})');
          if (state.containsKey('result') || state.containsKey('failed')) break;
        }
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
      timeout.cancel();
      cancel.close();
      stop();
      if (engine != null) _close(engine._handle);
    }
  }

  final Pointer<Void> _handle;
  PluginEngine._(String script)
    : _handle = using((arena) {
        if (script.contains('\u0000') ||
            utf8.encode(script).length > maxSourceBytes) {
          throw const FormatException('插件文件无效');
        }
        final handle = _open(script.toNativeUtf8(allocator: arena));
        if (handle == nullptr) {
          throw const FormatException('无法加载 JS 插件，请检查语法、默认导出和执行时间');
        }
        return handle;
      });

  Map<String, dynamic> _eval(String command) => using((arena) {
    final result = _step(_handle, command.toNativeUtf8(allocator: arena));
    if (result == nullptr) throw const FormatException('插件执行失败、超时或返回值过大');
    final data = jsonDecode(result.toDartString());
    if (data is! Map<String, dynamic>) throw const FormatException('插件结果无效');
    return data;
  });

  PluginManifest get manifest {
    final meta = _eval(_bootstrap);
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

  static final _bootstrap =
      '''
const __queue = [];
let __batchSize = 1;
if (typeof globalThis.__rengarSource === 'string') {
  if (__plugin.manifest.kind !== 'adapter') throw new Error();
  __plugin = __plugin.adapt(globalThis.__rengarSource);
  if (__plugin.manifest.kind === 'adapter') throw new Error();
}
let __state = {manifest:__plugin.manifest,adapt:typeof __plugin.adapt==='function',methods:${jsonEncode(PluginProvider.methods.values.toList())}.filter(name=>typeof __plugin[name]==="function")};
const __ctx = Object.freeze({
  request: options => new Promise((resolve,reject)=>__queue.push({options,resolve,reject}))
});
function __start(name,params) {
  __state = null;
  __batchSize = Object.hasOwn(params,'provider') ? 1 : 16;
  Promise.resolve().then(()=>__plugin[name](__ctx,params)).then(
    result=>{__state={result}},()=>{__state={failed:true}});
}
function __resume(response) {
  const pending=__queue.shift();
  if(response===null)pending.reject(new Error("Request failed"));
  else pending.resolve(response);
}
function __poll(){
  return JSON.stringify(__state ?? (__queue.length ? {requests:__queue.slice(0,__batchSize).map(p=>p.options)} : {}));
}
''';
}
