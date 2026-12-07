import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecordingRuntime extends CeruRuntime {
  final scripts = <String>[];

  @override
  Future<Map<String, dynamic>> searchPage({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) async {
    scripts.add(script);
    return {
      'items': [
        {
          'ref': {'id': 'song', 'providerId': providerId},
          'title': '歌曲',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> searchPlaylists({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) async => {'items': []};

  @override
  Future<Map<String, dynamic>> playlistCategories({
    required String script,
    required String providerId,
  }) async {
    scripts.add(script);
    return {'items': []};
  }
}

String script(String id, String provider) =>
    '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"$id","name":"$id","provides":{"providers":[{"id":"$provider","name":"$provider","protocols":["music.search@1","music.list@1","music.playlist@1"]}]}};
exports.activate = async ctx => {};
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('旧音源读取声明音质并保存各自的音质选择', () async {
    final dir = await Directory.systemTemp.createTemp('rengar-quality-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    final fixture = script('quality.plugin', 'test').replaceFirst(
      '"music.playlist@1"]',
      '"music.playlist@1", "music.resolve@1"], "qualities":["128k", "flac"]',
    );
    await File('${sourceDir.path}/first.js').writeAsString(fixture);
    const source = MusicSource(
      id: 'first',
      name: '音源',
      version: '',
      author: '',
      pluginId: 'quality.plugin',
    );
    SharedPreferences.setMockInitialValues({
      'sources': [jsonEncode(source.toJson())],
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final music = MusicController();
    await music.initialize();
    expect(music.sources.single.qualities, ['128k', 'flac']);
    expect(
      music.qualityForPlatform(
        music.sources.single,
        music.sources.single.platforms.single,
      ),
      'flac',
    );
    await music.selectPlatformQuality(
      music.sources.single,
      music.sources.single.platforms.single,
      '128k',
    );
    music.dispose();
    final restored = MusicController();
    await restored.initialize();
    expect(
      restored.qualityForPlatform(
        restored.sources.single,
        restored.sources.single.platforms.single,
      ),
      '128k',
    );
    await restored.removeSource(restored.sources.single);
    expect(
      (await SharedPreferences.getInstance()).getString('platform_qualities'),
      '{}',
    );
    restored.dispose();
  });

  test('平台偏好各自保存，迁移旧设置并在音源间隔离', () async {
    final dir = await Directory.systemTemp.createTemp(
      'rengar-platform-quality-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    const firstScript = """
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"first","name":"first","provides":{"providers":[
{"id":"tx","name":"QQ音乐","protocols":["music.resolve@1"],"qualities":["128k","flac"]},
{"id":"wy","name":"网易云音乐","protocols":["music.resolve@1"],"qualities":["64k","320k"]},
{"id":"kg","name":"酷狗音乐","protocols":["music.resolve@1"],"qualities":["flac"]},
{"id":"mix","name":"聚合","protocols":["music.search@1"]}]}};
exports.activate = async ctx => {};
""";
    const secondScript = """
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"second","name":"second","provides":{"providers":[
{"id":"tx","name":"QQ音乐","protocols":["music.resolve@1"],"qualities":["64k","320k","flac"]}]}};
exports.activate = async ctx => {};
""";
    await File('${sourceDir.path}/first.js').writeAsString(firstScript);
    await File('${sourceDir.path}/second.js').writeAsString(secondScript);
    const first = MusicSource(
      id: 'first',
      name: '一',
      version: '',
      author: '',
      pluginId: 'first',
    );
    const second = MusicSource(
      id: 'second',
      name: '二',
      version: '',
      author: '',
      pluginId: 'second',
    );
    SharedPreferences.setMockInitialValues({
      'sources': [jsonEncode(first.toJson()), jsonEncode(second.toJson())],
      'source_qualities': jsonEncode({'first': 'flac'}),
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final music = MusicController();
    await music.initialize();
    final a = music.sources.first;
    final b = music.sources.last;
    expect(music.qualityForPlatform(a, a.platforms[0]), 'flac');
    expect(music.qualityForPlatform(a, a.platforms[1]), '320k');
    expect(music.qualityForPlatform(a, a.platforms[2]), 'flac');
    expect(music.qualityForPlatform(a, a.platforms[3]), isNull);
    expect(music.qualityForPlatform(b, b.platforms.single), '320k');
    await music.selectPlatformQuality(a, a.platforms[0], '128k');
    await music.selectPlatformQuality(a, a.platforms[1], '64k');
    await music.selectPlatformQuality(b, b.platforms.single, 'flac');
    music.dispose();
    final restored = MusicController();
    await restored.initialize();
    final ra = restored.sources.first;
    final rb = restored.sources.last;
    expect(restored.qualityForPlatform(ra, ra.platforms[0]), '128k');
    expect(restored.qualityForPlatform(ra, ra.platforms[1]), '64k');
    expect(restored.qualityForPlatform(rb, rb.platforms.single), 'flac');
    await restored.removeSource(ra);
    expect(restored.qualityForPlatform(rb, rb.platforms.single), 'flac');
    restored.dispose();
  });

  test('平台选择按音源保存，首次和失效时使用第一个搜索平台', () async {
    final dir = await Directory.systemTemp.createTemp(
      'rengar-selected-platform-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    String providersScript(String id, List<String> ids) =>
        'exports.manifest = ${jsonEncode({
          'manifestVersion': 3,
          'engines': {'logicRuntime': 'ceru-js@1'},
          'id': id,
          'name': id,
          'provides': {
            'providers': [
              for (final provider in ids) {
                  'id': provider,
                  'name': provider,
                  'protocols': ['music.search@1'],
                },
            ],
          },
        })};\nexports.activate = async ctx => {};';
    final firstFile = File('${sourceDir.path}/first.js');
    final secondFile = File('${sourceDir.path}/second.js');
    await firstFile.writeAsString(providersScript('first', ['tx', 'kg', 'wy']));
    await secondFile.writeAsString(providersScript('second', ['mix', 'wy']));
    const first = MusicSource(
      id: 'first',
      name: '一',
      version: '',
      author: '',
      pluginId: 'first',
    );
    const second = MusicSource(
      id: 'second',
      name: '二',
      version: '',
      author: '',
      pluginId: 'second',
    );
    SharedPreferences.setMockInitialValues({
      'sources': [jsonEncode(first.toJson()), jsonEncode(second.toJson())],
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final music = MusicController();
    await music.initialize();
    expect(music.selectedProvider, 'tx'); // kg does not override the first.
    await Future.wait([music.selectProvider('kg'), music.selectProvider('wy')]);
    await music.selectSource(second);
    expect(music.selectedProvider, 'mix');
    await music.selectProvider('wy');
    await music.selectSource(first);
    expect(music.selectedProvider, 'wy');
    await music.selectSource(second);
    expect(music.selectedProvider, 'wy');
    music.dispose();

    final restored = MusicController();
    await restored.initialize();
    expect(restored.selectedSource?.id, 'second');
    expect(restored.selectedProvider, 'wy');
    await restored.selectSource(first);
    expect(restored.selectedProvider, 'wy');
    restored.dispose();

    await firstFile.writeAsString(providersScript('first', ['tx', 'kg']));
    final changed = MusicController();
    await changed.initialize();
    expect(changed.selectedProvider, 'tx');
    expect(
      jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          'selected_providers',
        )!,
      ),
      {'second': 'wy'},
    );
    await changed.removeSource(second);
    expect(
      jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          'selected_providers',
        )!,
      ),
      isEmpty,
    );
    changed.dispose();
  });

  test('切换音源后搜索和推荐使用所选插件，重启后恢复，删除后回退', () async {
    final dir = await Directory.systemTemp.createTemp('rengar-sources-');
    addTearDown(() => dir.delete(recursive: true));
    final sourceDir = await Directory('${dir.path}/sources').create();
    final firstScript = script('plugin.first', 'first');
    final secondScript = script('plugin.second', 'second');
    await File('${sourceDir.path}/first.js').writeAsString(firstScript);
    await File('${sourceDir.path}/second.js').writeAsString(secondScript);
    const first = MusicSource(
      id: 'first',
      name: '音源一',
      version: '',
      author: '',
      pluginId: 'plugin.first',
    );
    const second = MusicSource(
      id: 'second',
      name: '音源二',
      version: '',
      author: '',
      pluginId: 'plugin.second',
    );
    SharedPreferences.setMockInitialValues({
      'sources': [jsonEncode(first.toJson()), jsonEncode(second.toJson())],
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final runtime = RecordingRuntime();
    final music = MusicController(runtime: runtime);
    await music.initialize();
    expect(music.selectedSource?.id, 'first');
    expect(music.searchProviders.single.id, 'first');
    await music.search('搜索');
    expect(music.results.single.sourceId, 'first');
    await music.selectSource(second);
    expect(music.selectedSource?.id, 'second');
    expect(music.results, isEmpty);
    expect(music.searchProviders.single.id, 'second');
    await music.search('搜索');
    expect(music.results.single.sourceId, 'second');
    await music.recommendationCategories('second');
    expect(runtime.scripts, [firstScript, secondScript, secondScript]);
    expect(
      (await SharedPreferences.getInstance()).getString(
        MusicController.selectedSourcePreferenceKey,
      ),
      'second',
    );
    music.dispose();

    final restored = MusicController(runtime: runtime);
    await restored.initialize();
    expect(restored.selectedSource?.id, 'second');
    expect(restored.searchProviders.single.id, 'second');
    await restored.removeSource(second);
    expect(restored.selectedSource?.id, 'first');
    expect(restored.searchProviders.single.id, 'first');
    expect(
      (await SharedPreferences.getInstance()).getString(
        MusicController.selectedSourcePreferenceKey,
      ),
      'first',
    );
    await restored.removeSource(first);
    expect(restored.selectedSource, isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(
        MusicController.selectedSourcePreferenceKey,
      ),
      isNull,
    );
    restored.dispose();
  });
}
