import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/source_download.dart';

void main() {
  late HttpServer server;
  late String baseUrl;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.address}:${server.port}';
    server.listen((request) async {
      switch (request.uri.path) {
        case '/source':
          request.response.write('export default {}');
        case '/large':
          request.response.bufferOutput = false;
          request.response.add(List.filled(maxSourceBytes + 1, 65));
        case '/missing':
          request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('下载远程音源并保留原始内容', () async {
    expect(
      utf8.decode(await downloadSource(' $baseUrl/source ')),
      'export default {}',
    );
  });

  test('拒绝无效地址、失败响应和超出大小限制的内容', () async {
    for (final url in [
      'file:///source.js',
      'http://example.org/plugin.js',
      '$baseUrl/missing',
      '$baseUrl/large',
    ]) {
      await expectLater(downloadSource(url), throwsFormatException);
    }
  });
}
