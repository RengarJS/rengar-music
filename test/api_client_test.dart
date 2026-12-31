import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/api_client.dart';

void main() {
  test('公共请求发送 JSON，自动附加 Bearer 令牌并拦截业务错误、401 和异常响应', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var unauthorizedCalls = 0;
    String? authHeaderSeen;
    final api = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      tokenProvider: () => 'tok-123',
      onUnauthorized: () {
        unauthorizedCalls++;
      },
    );
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.headers.contentType?.mimeType, 'application/json');
      expect(request.headers.value('accept'), 'application/json');
      authHeaderSeen = request.headers.value(HttpHeaders.authorizationHeader);
      expect(jsonDecode(await utf8.decoder.bind(request).join()), {
        'email': 'me@example.com',
      });
      final (status, body) = switch (request.uri.path) {
        '/ok' => (200, '{"code":"000000","data":{"id":1}}'),
        '/bool' => (200, '{"code":"000000","data":true}'),
        '/empty' => (200, '{"code":"000000","data":null}'),
        '/error' => (200, '{"code":"-1","message":"invalid"}'),
        '/login' => (400, '{"code":"-1","message":"邮箱或密码错误","data":null}'),
        '/private' => (401, '{"code":"401","message":"unauthorized"}'),
        '/bad' => (200, '{"code":"000000","data":42}'),
        _ => (502, '<html>'),
      };
      request.response.statusCode = status;
      request.response.add(utf8.encode(body));
      await request.response.close();
    });
    Future<Map<String, dynamic>> post(String path, {bool auth = true}) =>
        api.post(path, {'email': 'me@example.com'}, auth);

    expect(await post('ok'), {'id': 1});
    expect(authHeaderSeen, 'Bearer tok-123');
    expect(await post('ok', auth: false), {'id': 1});
    expect(authHeaderSeen, isNull);
    expect(await api.postBool('bool', {'email': 'me@example.com'}), isTrue);
    expect(await post('empty'), isEmpty);
    await expectLater(
      post('error'),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'message', 'invalid'),
      ),
    );
    await expectLater(
      post('login', auth: false),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 400)
            .having((e) => e.message, 'message', '邮箱或密码错误'),
      ),
    );
    await expectLater(
      post('private'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 401)
            .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
      ),
    );
    expect(unauthorizedCalls, 1);
    for (final path in ['bad', 'html']) {
      await expectLater(
        post(path),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', '服务器响应异常'),
        ),
      );
    }
  });
}
