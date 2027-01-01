import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_worker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _data = [
  'search',
  'discover',
  'playlist.list',
  'playlist.detail',
  'rank.detail',
  'lyrics.get',
];
const _play = ['music.resolve'];

Map<String, dynamic> _meta(
  String version, {
  String id = CatalogPlugin.id,
  List<String> capabilities = _data,
}) => {
  'manifest': {
    'apiVersion': 1,
    'id': id,
    'name': 'Example',
    'version': version,
    'providers': [
      for (final platform in CatalogPlugin.platforms)
        {'id': platform, 'name': platform, 'capabilities': capabilities},
    ],
    if (id == CatalogPlugin.id)
      'aggregate': {
        'capabilities': ['search', 'discover', 'playlist.list'],
      },
  },
  'methods': [
    for (final action in capabilities) PluginProvider.methods[action],
  ],
};

class _FakeWorker extends Fake implements PluginWorker {
  @override
  Future<Map<String, dynamic>> open(
    String script,
    String workerSource, {
    Future<void>? cancelled,
  }) async => jsonDecode(script) as Map<String, dynamic>;
  @override
  Future<void> close() async {}
}

class _Player extends Fake implements AudioPlayer {
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<PlayerException> get errorStream => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

MusicSource _source(String id, List<String> capabilities) => MusicSource(
  id: id,
  name: id,
  pluginId: id,
  author: '',
  version: '1',
  platforms: [PluginProvider(id: 'tx', name: 'QQ', capabilities: capabilities)],
);

class _DeferredCatalog extends Fake implements CatalogStore {
  int calls = 0;
  bool offline = false;
  final download = Completer<CatalogPlugin?>();
  @override
  Future<CatalogPlugin?> read() async => null;
  @override
  Future<CatalogPlugin?> update(CatalogPlugin? current) async {
    calls++;
    if (offline) throw const SocketException('offline');
    return download.future;
  }
}

void main() {
  setUp(() {
    final previous = PluginEngine.createWorker;
    PluginEngine.createWorker = _FakeWorker.new;
    addTearDown(() => PluginEngine.createWorker = previous);
  });

  test('匿名首装，版本相同和降级跳过，坏更新保留旧版，损坏后重新安装', () async {
    final root = await Directory.systemTemp.createTemp('catalog-test-');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var version = '2.0.0';
    var script = _meta(version);
    var downloads = 0;
    var checks = 0;
    var corrupt = false;
    var redirect = false;
    var url = '/plugin/data.js';
    server.listen((req) async {
      expect(req.headers.value('authorization'), isNull);
      final bytes = utf8.encode(jsonEncode(script));
      await req.drain<void>();
      if (req.uri.path == '/plugin/version') {
        checks++;
        expect(req.method, 'POST');
        req.response.write(
          jsonEncode({
            'code': '000000',
            'data': {
              'version': version,
              'id': CatalogPlugin.id,
              'downloadUrl': url,
              'sha256': sha256.convert(bytes).toString(),
              'size': bytes.length,
            },
          }),
        );
      } else {
        downloads++;
        expect(req.method, 'GET');
        expect(req.uri.path, '/plugin/data.js');
        if (redirect) {
          req.response.statusCode = 302;
          req.response.headers.set('Location', '/wrong');
        } else {
          if (corrupt) bytes[0] ^= 1;
          req.response.add(bytes);
        }
      }
      await req.response.close();
    });
    final store = CatalogStore(
      directory: () async => root,
      api: ApiClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        tokenProvider: () => 'private',
      ),
    );
    expect(await store.read(), isNull);
    final initial = (await store.update(null))!;
    expect(initial.source.version, '2.0.0');
    final cached = await store.read();
    expect(cached!.script, initial.script);
    expect(cached.source.aggregate!.canSearch, isTrue);
    expect(await store.update(cached), isNull);
    version = '1.9.0';
    expect(await store.update(cached), isNull);
    expect(checks, 3);
    expect(downloads, 1);
    version = '2.1.0';
    url = 'https://other.example/plugin.js';
    await expectLater(store.update(cached), throwsFormatException);
    expect(downloads, 1);
    url = '/plugin/data.js';
    redirect = true;
    await expectLater(store.update(cached), throwsFormatException);
    redirect = false;
    corrupt = true;
    await expectLater(store.update(cached), throwsFormatException);
    corrupt = false;
    await expectLater(
      store.update(cached),
      throwsFormatException,
    ); // Wrong version inside file.
    script = _meta(version, id: 'foreign');
    await expectLater(store.update(cached), throwsFormatException);
    script = _meta(version, capabilities: [..._data, ..._play]);
    await expectLater(store.update(cached), throwsFormatException);
    expect((await store.read())!.source.version, '2.0.0');
    script = _meta(version);
    await store.update(cached);
    expect((await store.read())!.source.version, '2.1.0');
    final file = File('${root.path}/catalog/data.js');
    await file.writeAsString('modified', mode: FileMode.append);
    expect(await store.read(), isNull);
    expect((await store.update(await store.read()))!.source.version, '2.1.0');
  });

  test('保留适配器和两种插件，导入混合插件、纯数据及保留标识在确认前失败', () async {
    final store = _DeferredCatalog();
    store.download.complete(
      CatalogPlugin(_source(CatalogPlugin.id, _data), 'test'),
    );
    final music = MusicController(player: _Player(), catalogStore: store);
    addTearDown(music.dispose);
    for (final invalid in [
      _meta('1', id: 'partial', capabilities: ['search', ..._play]),
      _meta('1', id: 'words', capabilities: ['lyrics.get']),
      _meta('1', id: 'data'),
      _meta('1', capabilities: [..._data, ..._play]),
    ]) {
      await expectLater(
        music.importSource(
          fileBytes: utf8.encode(jsonEncode(invalid)),
          confirm: (_, _) async => fail('不应进入确认'),
        ),
        throwsFormatException,
      );
    }
    for (final valid in [
      _meta('1', id: 'full', capabilities: [..._data, ..._play]),
      _meta('1', id: 'play', capabilities: _play),
      _meta('1', id: 'stream', capabilities: [..._play, 'audio.transform']),
      {
        'manifest': {
          'id': 'adapter',
          'name': 'adapter',
          'apiVersion': 1,
          'version': '1',
          'kind': 'adapter',
        },
        'adapt': true,
      },
    ]) {
      final result = await music.importSource(
        fileBytes: utf8.encode(jsonEncode(valid)),
        confirm: (_, _) async => false,
      );
      expect(result, SourceImportResult.cancelled);
    }
  });

  test('缺少平台数据时阻止播放插件导入，完整插件可导入，恢复后允许重试', () async {
    final store = _DeferredCatalog()..offline = true;
    SharedPreferences.setMockInitialValues({
      'js_plugins_v1': [
        jsonEncode(_source('full', [..._data, ..._play]).toJson()),
      ],
    });
    final music = MusicController(player: _Player(), catalogStore: store);
    addTearDown(music.dispose);
    await music.initialize();
    await Future<void>.delayed(Duration.zero);
    var confirmations = 0;
    Future<SourceImportResult> attempt(List<String> caps) => music.importSource(
      fileBytes: utf8.encode(
        jsonEncode(_meta('1', id: 'incoming', capabilities: caps)),
      ),
      confirm: (_, _) async {
        confirmations++;
        return false;
      },
    );
    await expectLater(
      attempt(_play),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('请导入完整功能插件'),
        ),
      ),
    );
    await expectLater(
      attempt([..._play, 'audio.transform']),
      throwsFormatException,
    );
    expect(confirmations, 0);
    expect(music.sources.single.id, 'full');
    expect(await attempt([..._data, ..._play]), SourceImportResult.cancelled);
    expect(confirmations, 1);
    store.offline = false;
    store.download.complete(
      CatalogPlugin(_source(CatalogPlugin.id, _data), 'test'),
    );
    expect(await attempt(_play), SourceImportResult.cancelled);
    expect(confirmations, 2);
  });

  test('冷启动失败后切到播放插件补装，合并并发请求，安装后不重复检查', () async {
    final store = _DeferredCatalog()..offline = true;
    SharedPreferences.setMockInitialValues({
      'js_plugins_v1': [
        jsonEncode(_source('full', [..._data, ..._play]).toJson()),
        jsonEncode(_source('play', _play).toJson()),
      ],
    });
    final music = MusicController(player: _Player(), catalogStore: store);
    addTearDown(music.dispose);
    await music.initialize();
    await Future<void>.delayed(Duration.zero);
    await music.ensureCatalog();
    expect(store.calls, 1);
    expect(music.discoverySource('tx')!.id, 'full');
    store.offline = false;
    await music.selectSource(music.sources.last);
    expect(music.loadingCatalog, isTrue);
    final pending = music.ensureCatalog();
    expect(store.calls, 2);
    store.download.complete(
      CatalogPlugin(_source(CatalogPlugin.id, _data), 'test'),
    );
    await pending;
    expect(music.discoverySource('tx')!.id, CatalogPlugin.id);
    await music.ensureCatalog();
    expect(store.calls, 2);
  });

  test('冷启动不等待下载，忽略旧混合插件，播放插件使用同平台数据，完整插件自给', () async {
    final store = _DeferredCatalog();
    SharedPreferences.setMockInitialValues({
      'js_plugins_v1': [
        for (final item in [
          _source('legacy', ['search', ..._play]),
          _source('data', _data),
          _source('play', _play),
          _source('full', [..._data, ..._play]),
        ])
          jsonEncode(item.toJson()),
      ],
    });
    final music = MusicController(player: _Player(), catalogStore: store);
    addTearDown(music.dispose);
    await music.initialize().timeout(const Duration(seconds: 3));
    expect(music.sources.map((s) => s.id), ['play', 'full']);
    expect(music.selectedSource!.id, 'play');
    expect(music.searchProviders, isEmpty);
    final loaded = Completer<void>();
    music.addListener(() {
      if (!loaded.isCompleted && music.searchProviders.isNotEmpty) {
        loaded.complete();
      }
    });
    store.download.complete(
      CatalogPlugin(_source(CatalogPlugin.id, _data), 'example'),
    );
    await loaded.future.timeout(const Duration(seconds: 3));
    expect(music.searchProviders.single.id, 'tx');
    expect(music.discoverySource('tx')!.id, CatalogPlugin.id);
    final song = music.dataSong({
      'id': 'mid',
      'provider': 'tx',
      'title': 'demo',
      'qualities': ['flac'],
    }, CatalogPlugin.id);
    expect(song.dataQualities, ['flac']);
    expect(music.playbackSourceFor(song)!.id, 'play');
    await music.selectSource(music.sources.last);
    expect(music.discoverySource('tx')!.id, 'full');
    expect(music.enabledSources.single.id, 'full');
  });

  test('旧配置优先保留选中插件，切换时互斥，关闭后允许全部停用', () async {
    SharedPreferences.setMockInitialValues({
      'selected_js_plugin_v1': 'b',
      'js_plugins_v1': [
        for (final id in ['a', 'b']) jsonEncode(_source(id, _play).toJson()),
      ],
    });
    final music = MusicController(
      player: _Player(),
      catalogStore: _DeferredCatalog(),
    );
    addTearDown(music.dispose);
    await music.initialize();
    expect(music.enabledSources.single.id, 'b');
    await music.enableSource(music.sources.first, true);
    expect(music.enabledSources.single.id, 'a');
    expect(music.pluginEnabled(music.sources.last), isFalse);
    await music.enableSource(music.sources.first, false);
    expect(music.enabledSources, isEmpty);
    expect(music.selectedSource, isNull);
  });
}
