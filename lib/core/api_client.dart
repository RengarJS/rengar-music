import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_environment.dart';

class ApiClient {
  const ApiClient({this.baseUrl = AppEnvironment.apiBaseUrl});
  final String baseUrl;

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object> body,
  ) async {
    final client = HttpClient();
    Future<Map<String, dynamic>> send() async {
      final request = await client.postUrl(Uri.parse('$baseUrl/$path'));
      _interceptRequest(request, body);
      return _interceptResponse(await request.close());
    }

    try {
      return await send().timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ApiException('请求超时，请稍后重试');
    } on IOException {
      throw const ApiException('请求失败，请检查网络后重试');
    } on FormatException {
      throw const ApiException('服务器响应异常');
    } finally {
      client.close(force: true);
    }
  }

  void _interceptRequest(HttpClientRequest request, Map<String, Object> body) {
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.add(utf8.encode(jsonEncode(body)));
  }

  Future<Map<String, dynamic>> _interceptResponse(
    HttpClientResponse response,
  ) async {
    final status = response.statusCode;
    final json = jsonDecode(await utf8.decoder.bind(response).join());
    if (json is! Map<String, dynamic> || json['code'] is! String) {
      throw const ApiException('服务器响应异常');
    }
    if (status != HttpStatus.ok || json['code'] != '000000') {
      final message = json['message'];
      throw ApiException(
        message is String && message.isNotEmpty ? message : '请求失败',
        status,
      );
    }
    return switch (json['data']) {
      null => {},
      Map<String, dynamic> data => data,
      _ => throw const ApiException('服务器响应异常'),
    };
  }
}

class ApiException implements Exception {
  const ApiException(this.message, [this.status]);
  final String message;
  final int? status;
}
