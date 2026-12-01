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
  Future<List<Map<String, dynamic>>> search({
    required String script,
    required String providerId,
    required String query,
  }) async {
    scripts.add(script);
    return [
      {
        'ref': {'id': 'song', 'providerId': providerId},
        'title': '歌曲',
      },
    ];
  }

  @override
  Future<Map<String, dynamic>> searchPlaylists({
    required String script,
    required String providerId,
    required String query,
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
    expect(music.qualityForSource(music.sources.single), '128k');
    await music.selectQuality(music.sources.single, 'flac');
    music.dispose();
    final restored = MusicController();
    await restored.initialize();
    expect(restored.qualityForSource(restored.sources.single), 'flac');
    await restored.removeSource(restored.sources.single);
    expect(
      (await SharedPreferences.getInstance()).getString('source_qualities'),
      '{}',
    );
    restored.dispose();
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
