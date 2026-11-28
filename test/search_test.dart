import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rengar_music/core/music.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('搜索保留原始字段并对查询参数编码', () async {
    final client = MockClient((request) async {
      expect(request.url.queryParameters['q'], '歌手 & 歌曲');
      expect(request.url.queryParameters['platform'], 'test');
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'songs': [
              {
                'id': '1',
                'title': '歌曲',
                'artist': '歌手',
                'source': 'test',
                'songmid': 'abc',
              },
            ],
          }),
        ),
        200,
      );
    });
    final controller = MusicController(client: client);
    await controller.setEndpoint('https://example.com/search?platform=test');
    await controller.search('歌手 & 歌曲');
    expect(controller.results.single.title, '歌曲');
    expect(controller.results.single.raw['songmid'], 'abc');
    expect(controller.error, isNull);
    controller.dispose();
  });

  test('搜索服务必须使用 HTTPS', () async {
    final controller = MusicController();
    await expectLater(
      controller.setEndpoint('http://example.com'),
      throwsFormatException,
    );
    controller.dispose();
  });
}
