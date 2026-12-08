import 'dart:async';
import 'dart:io';

const maxSourceBytes = 4 * 1024 * 1024;

Future<List<int>> downloadSource(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('请输入有效的 HTTP 或 HTTPS 地址');
  }

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 12));
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode != HttpStatus.ok) {
      throw const FormatException('音源下载失败，请检查地址后重试');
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
    throw const FormatException('音源下载超时，请检查网络后重试');
  } on SocketException {
    throw const FormatException('音源下载失败，请检查网络后重试');
  } on HttpException {
    throw const FormatException('音源下载失败，请检查网络后重试');
  } finally {
    client.close(force: true);
  }
}
