import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_environment.dart';

class ApiClient {
  const ApiClient({
    this.baseUrl = AppEnvironment.apiBaseUrl,
    this.tokenProvider,
    this.onUnauthorized,
  });

  final String baseUrl;
  final String? Function()? tokenProvider;
  final FutureOr<void> Function()? onUnauthorized;

  Future<Object?> postRaw(
    String path, [
    Map<String, Object?> body = const {},
    bool auth = true,
    String? bearerToken,
  ]) async {
    final token = auth ? (bearerToken ?? tokenProvider?.call()) : null;
    final client = HttpClient();
    Future<Object?> send() async {
      final request = await client.postUrl(Uri.parse('$baseUrl/$path'));
      _interceptRequest(request, body, token: token);
      return _interceptResponse(await request.close(), sentToken: token != null);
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

  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?> body = const {},
    bool auth = true,
  ]) async {
    final data = await postRaw(path, body, auth);
    return switch (data) {
      null => {},
      Map<String, dynamic> map => map,
      _ => throw const ApiException('服务器响应异常'),
    };
  }

  Future<bool> postBool(
    String path, [
    Map<String, Object?> body = const {},
    bool auth = true,
    String? bearerToken,
  ]) async {
    final data = await postRaw(path, body, auth, bearerToken);
    if (data is bool) return data;
    throw const ApiException('服务器响应异常');
  }

  void _interceptRequest(
    HttpClientRequest request,
    Map<String, Object?> body, {
    String? token,
  }) {
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (token != null && token.isNotEmpty) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    request.add(utf8.encode(jsonEncode(body)));
  }

  Future<Object?> _interceptResponse(
    HttpClientResponse response, {
    required bool sentToken,
  }) async {
    final status = response.statusCode;
    final raw = await utf8.decoder.bind(response).join();
    final json = jsonDecode(raw);
    if (json is! Map<String, dynamic> || json['code'] is! String) {
      throw const ApiException('服务器响应异常');
    }
    if (status == HttpStatus.unauthorized) {
      if (sentToken) {
        try {
          await onUnauthorized?.call();
        } catch (_) {}
      }
      final message = json['message'];
      throw ApiException(
        message is String && message.isNotEmpty && message != 'unauthorized'
            ? message
            : '登录状态已过期，请重新登录',
        status,
      );
    }
    if (status != HttpStatus.ok || json['code'] != '000000') {
      final message = json['message'];
      throw ApiException(
        message is String && message.isNotEmpty ? message : '请求失败',
        status,
      );
    }
    return json['data'];
  }
}

class ApiException implements Exception {
  const ApiException(this.message, [this.status]);
  final String message;
  final int? status;

  bool get isUnauthorized => status == HttpStatus.unauthorized;

  @override
  String toString() => message;
}
