import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

void main() {
  late HttpServer server;
  late String baseUrl;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      if (request.uri.path == '/redirect') {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'http://localhost:${server.port}/source',
        );
      } else {
        request.response.write('音源脚本');
      }
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('音源更新可请求本机地址及重定向到 localhost', () async {
    const runtime = CeruRuntime();
    for (final path in ['/source', '/redirect']) {
      expect(
        utf8.decode(await runtime.downloadUpdate('$baseUrl$path')),
        '音源脚本',
      );
    }
  });

  test('音源请求仍拒绝不支持的协议和包含凭据的地址', () async {
    const runtime = CeruRuntime();
    for (final url in ['file:///source', 'http://user@127.0.0.1/source']) {
      await expectLater(runtime.downloadUpdate(url), throwsA(isA<Exception>()));
    }
  });
}
