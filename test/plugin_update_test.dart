import 'plugin_browser.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/source_download.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  useBrowserPlugins();
  late HttpServer server;
  late String baseUrl;
  late String version, pluginId, updatePath;
  late List<String> requests;
  late bool invalidPlugin;

  setUp(() async {
    version = '1.0.0';
    pluginId = 'test.online';
    updatePath = '/plugin';
    requests = [];
    invalidPlugin = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      requests.add(request.uri.path);
      if (request.uri.path == '/redirect') {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'http://localhost:${server.port}/source',
        );
      } else if (request.uri.path == '/plugin' ||
          request.uri.path == '/latest') {
        request.response.headers.contentType = ContentType(
          'application',
          'javascript',
          charset: 'utf-8',
        );
        request.response.write(
          invalidPlugin
              ? 'export default {}'
              : '''
export default {
  manifest: {
    apiVersion: 1, id: '$pluginId', name: 'Online test', version: '$version',
    updateUrl: '$baseUrl$updatePath',
    providers: [{ id: 'tone', name: 'Tone', capabilities: ['search','music.resolve'] }]
  },
  resolve() {},
  search() { return { items: [{ id: 'song', title: '$version' }] }; }
}
''',
        );
      } else {
        request.response.write('export default {}');
      }
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('音源更新可请求本机地址及重定向到 localhost', () async {
    for (final path in ['/source', '/redirect']) {
      expect(
        utf8.decode(await downloadSource('$baseUrl$path')),
        'export default {}',
      );
    }
  });

  test('音源请求仍拒绝不支持的协议和包含凭据的地址', () async {
    for (final url in ['file:///source', 'http://user@127.0.0.1/source']) {
      await expectLater(downloadSource(url), throwsA(isA<Exception>()));
    }
  });

  test('在线导入、更新校验、取消及更新地址迁移', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp(
      'online_plugin_test_',
    );
    addTearDown(() => directory.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final music = MusicController(player: _Player());
    addTearDown(music.dispose);

    await HttpOverrides.runWithHttpOverrides(() async {
      expect(
        await music.importSource(
          url: '$baseUrl/plugin',
          confirm: (manifest, existing) async {
            expect(existing, isNull);
            expect(manifest.updateUrl.toString(), '$baseUrl/plugin');
            return true;
          },
        ),
        SourceImportResult.imported,
      );
      final originalSource = music.selectedSource!;
      final localId = originalSource.id;
      final pluginFile = File('${directory.path}/plugins/$localId.js');
      final original = await pluginFile.readAsString();
      final bytes = utf8.encode(original);
      expect(
        await music.importSource(
          fileBytes: bytes,
          confirm: (_, _) async => fail('同版本不应弹窗'),
        ),
        SourceImportResult.sameVersion,
      );
      expect(
        await music.importSource(
          fileBytes: utf8.encode(original.replaceFirst('1.0.0', '2.0.0')),
          confirm: (incoming, existing) async {
            expect(existing?.id, localId);
            expect(incoming.version, '2.0.0');
            return false;
          },
        ),
        SourceImportResult.cancelled,
      );
      expect(await pluginFile.readAsString(), original);
      for (final invalid in [<int>[], Uint8List(maxSourceBytes + 1)]) {
        await expectLater(
          music.importSource(
            fileBytes: invalid,
            confirm: (_, _) async => fail('无效文件'),
          ),
          throwsFormatException,
        );
      }
      var confirmations = 0;
      Future<SourceUpdateResult> check({bool accept = true}) =>
          music.updateSource(
            music.selectedSource!,
            confirm: (_) async {
              confirmations++;
              return accept;
            },
          );

      for (final oldVersion in ['1.0.0', '1.0.0+build.2', '0.9.9']) {
        version = oldVersion;
        expect(await check(), SourceUpdateResult.upToDate);
      }
      expect(confirmations, 0);
      version = '1.1.0';
      pluginId = 'test.other';
      await expectLater(check(), throwsFormatException);
      pluginId = 'test.online';
      invalidPlugin = true;
      await expectLater(check(), throwsFormatException);
      invalidPlugin = false;
      expect(await check(accept: false), SourceUpdateResult.cancelled);
      expect(music.selectedSource?.version, '1.0.0');
      expect(await pluginFile.readAsString(), original);

      await pluginFile.writeAsString(
        original.replaceFirst(
          "capabilities: ['search','music.resolve']",
          "capabilities: ['search','music.resolve'], qualities: ['128k']",
        ),
      );
      updatePath = '/latest';
      expect(await check(), SourceUpdateResult.updated);
      expect(music.selectedSource?.id, localId);
      expect(music.selectedSource?.version, '1.1.0');
      await music.search('song');
      expect(music.searchSections.single.pages.single.single['title'], '1.1.0');
      version = '1.1.1';
      expect(await check(), SourceUpdateResult.updated);
      expect(requests.last, '/latest');
      expect(music.selectedSource?.version, '1.1.1');
      version = '1.0.5';
      expect(
        await music.updateSource(
          originalSource,
          confirm: (_) async {
            fail('较旧版本不应请求替换');
          },
        ),
        SourceUpdateResult.upToDate,
      );
      expect(music.selectedSource?.version, '1.1.1');
    }, _RealHttpOverrides());
  });
}
