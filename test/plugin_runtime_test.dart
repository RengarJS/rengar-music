import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_runtime.dart';

void main() {
  final example = File('examples/plugin.json').readAsStringSync();
  const runtime = PluginRuntime();
  test('插件列表与选择可持久化', () async {
    SharedPreferences.setMockInitialValues({
      'sources': <String>['unused'],
      'local_library': 'unused',
      'downloads': 'unused',
      'playback_queue': 'unused',
    });
    final storage = MusicStorage();
    expect(await storage.readSources(), isEmpty);
    expect(await storage.readLibrary(), isNull);
    expect(await storage.readDownloads(), isNull);
    expect(await storage.readPlaybackQueue(), isNull);
    await storage.saveSources(['demo']);
    await storage.saveSelectedSource('demo');
    expect(await storage.readSelectedSource(), 'demo');
    expect(await storage.readSources(), ['demo']);
  });

  test('只接受 v1 清单和安全地址，拒绝重复平台', () {
    final data = jsonDecode(example);
    expect(PluginManifest.parse(example).providers.single.canResolve, isTrue);
    for (final invalid in [
      'exports.manifest = {};',
      example.replaceFirst('"apiVersion": 1', '"apiVersion": 2'),
      example.replaceFirst('127.0.0.1', 'example.org'),
      example.replaceFirst('127.0.0.1', 'user@localhost'),
      example.replaceFirst('search"', 'unknown"'),
    ]) {
      expect(() => PluginManifest.parse(invalid), throwsFormatException);
    }
    data['providers'].add(data['providers'][0]);
    expect(() => PluginManifest.parse(jsonEncode(data)), throwsFormatException);
  });
  test('本机第三方插件搜索、分页和播放，禁止越权平台和流处理', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final manifestJson = example.replaceAll('8765', '${server.port}');
    final requests = <Map>[];
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      requests.add(body);
      final response = switch (body['action']) {
        'search' => {
          'items': [
            {
              'id': 'x',
              'title': '白噪声',
              'artists': ['示例'],
            },
          ],
          'nextCursor': 'b',
        },
        'music.resolve' => {
          'url': 'https://example.org/audio',
          if (body['id'] == 'bad') 'stream': {},
        },
        _ => {'lines': []},
      };
      request.response.add(utf8.encode(jsonEncode(response)));
      await request.response.close();
    });
    final page = await runtime.searchPage(
      manifestJson: manifestJson,
      providerId: 'tone',
      query: '白',
      cursor: 'a',
    );
    expect(requests.single, {
      'action': 'search',
      'apiVersion': 1,
      'provider': 'tone',
      'query': '白',
      'cursor': 'a',
    });
    expect(page['nextCursor'], 'b');
    final song = Song.fromPlugin(page['items'][0], sourceId: 'example');
    expect(song.artist, '示例');
    expect(song.source, 'tone');
    final result = await runtime.resolve(
      manifestJson: manifestJson,
      providerId: song.source,
      id: song.id,
      quality: 'wav',
    );
    expect(result['ok'], true);
    expect(requests.last['id'], 'x');
    expect(requests.last['quality'], 'wav');
    expect(
      (await runtime.lyrics(
        manifestJson: manifestJson,
        providerId: 'tone',
        id: song.id,
      ))['lines'],
      isEmpty,
    );
    await expectLater(
      runtime.resolve(
        manifestJson: manifestJson,
        providerId: 'tone',
        id: 'bad',
      ),
      throwsA(isA<PluginException>()),
    );
    await expectLater(
      runtime.search(
        manifestJson: manifestJson,
        providerId: 'unknown',
        query: 'x',
      ),
      throwsFormatException,
    );
    await expectLater(
      runtime.lyrics(
        manifestJson: manifestJson.replaceFirst(', "lyrics.get"', ''),
        providerId: 'tone',
        id: song.id,
      ),
      throwsFormatException,
    );
    await expectLater(
      runtime.resolve(
        manifestJson: manifestJson,
        providerId: 'tone',
        id: song.id,
        cancellationToken: PluginCancellationToken()..cancel(),
      ),
      throwsA(isA<PluginOperationCancelled>()),
    );
    expect(requests.length, 4);
  });
}
