import 'dart:async';
import 'dart:io';

import 'plugin_manifest.dart';

const maxSourceBytes = 4 * 1024 * 1024;

Future<List<int>> downloadSource(
  String url, {
  bool allowRedirects = true,
}) async {
  var uri = pluginUrl(url.trim());
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    late HttpClientResponse response;
    for (var redirects = 0; ; redirects++) {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.followRedirects = false;
      response = await request.close().timeout(const Duration(seconds: 12));
      if (!response.isRedirect) break;
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (!allowRedirects || redirects >= 5 || location == null) {
        throw const FormatException('插件地址重定向无效');
      }
      uri = pluginUrl(uri.resolve(location).toString());
      await response.drain<void>().timeout(const Duration(seconds: 12));
    }
    if (response.statusCode != HttpStatus.ok) {
      throw const FormatException('插件下载失败，请检查地址后重试');
    }
    if (response.contentLength > maxSourceBytes) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 12))) {
      if (bytes.length + chunk.length > maxSourceBytes) {
        throw const FormatException('请选择小于 4 MB 的插件文件');
      }
      bytes.addAll(chunk);
    }
    if (bytes.isEmpty) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    return bytes;
  } on TimeoutException {
    throw const FormatException('插件下载超时，请检查网络后重试');
  } on SocketException {
    throw const FormatException('插件下载失败，请检查网络后重试');
  } on HttpException {
    throw const FormatException('插件下载失败，请检查网络后重试');
  } finally {
    client.close(force: true);
  }
}
