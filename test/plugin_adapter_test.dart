import 'plugin_browser.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_engine.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

void main() {
  useBrowserPlugins();
  TestWidgetsFlutterBinding.ensureInitialized();
  late MusicController music;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('adapter_test_');
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    music = MusicController(player: _Player());
    addTearDown(music.dispose);
  });

  Future<SourceImportResult> load(String script) => music.importSource(
    fileBytes: utf8.encode(script),
    chooseAdapter: (choices) async => choices.single,
    confirm: (_, _) async => true,
  );

  test('适配器能加载包含大资源的脚本', () async {
    await load(await File('examples/adapter.js').readAsString());
    final raw = await File('examples/tone-source.js').readAsString();
    await load('$raw\nmodule.exports.resource = "${'a' * (2 * 1024 * 1024)}";');
    expect(music.selectedSource?.pluginId, 'example.tone.source');
  });

  test('适配器平级导入、复用、更新和依赖保护', () async {
    final adapter = await File('examples/adapter.js').readAsString();
    final raw = await File('examples/tone-source.js').readAsString();
    await expectLater(load(raw), throwsFormatException);
    await expectLater(
      load(adapter.replaceFirst('adapt(source)', 'bad(source)')),
      throwsFormatException,
    );
    await load(adapter);
    expect(music.selectedSource, isNull);
    await load(raw);
    await load(raw.replaceFirst('tone.source', 'tone.second'));
    final first = music.sources.first;
    expect(music.enabledSources.length, 2);
    expect(
      MusicSource.fromJson(music.selectedSource!.toJson()).adapterId,
      first.pluginId,
    );
    await music.search('适配测试');
    expect(music.searchSections.single.pages.single.single['title'], '适配测试');
    final resolved = await music.runtime.resolve(
      script: PluginEngine.bind(adapter, raw),
      providerId: 'tone',
      id: 'a4',
    );
    expect(resolved['url'], 'https://example.org/a4.wav');
    await expectLater(music.enableSource(first, false), throwsFormatException);
    await expectLater(music.removeSource(first), throwsFormatException);
    final update = adapter.replaceFirst('1.0.0', '2.0.0');
    await expectLater(
      load(update.replaceFirst('id: api.id', "id: 'different'")),
      throwsFormatException,
    );
    expect(music.sources.first, first);
    expect(await load(update), SourceImportResult.replaced);
    final bound = music.enabledSources.toList();
    for (final item in bound) {
      await music.enableSource(item, false);
    }
    final updated = music.sources.first;
    await music.enableSource(updated, false);
    await expectLater(
      music.enableSource(bound.first, true),
      throwsFormatException,
    );
    await music.enableSource(updated, true);
    await music.enableSource(bound.first, true);
    await music.search('更新后');
    expect(music.searchSections.single.pages.single.single['title'], '更新后');
    for (final s in bound) {
      await music.removeSource(s);
    }
    await music.removeSource(music.sources.single);
    expect(music.sources, isEmpty);
  });

  test('纯歌词数据插件可独立补齐歌词，不占用搜索或播放', () async {
    await load("""export default {
manifest:{apiVersion:1,id:'words',name:'Words',version:'1',
providers:[{id:'tone',name:'Tone',capabilities:['lyrics.get']}]},
lyrics(){return {lines:[{startTimeMs:0,text:'歌词'}]}}}""");
    expect(pluginType(music.dataPlugins.single.platforms), '数据插件');
    expect(music.searchProviders, isEmpty);
    expect(music.selectedSource, isNull);
    await load("""export default {
manifest:{apiVersion:1,id:'catalog',name:'Catalog',version:'1',
providers:[{id:'tone',name:'Tone',capabilities:['search']}]},
search(){return {items:[{id:'song',title:'title'}]}}}""");
    await load("""export default {
manifest:{apiVersion:1,id:'audio',name:'Audio',version:'1',
providers:[{id:'tone',name:'Tone',capabilities:['music.resolve']}]},
resolve(){return {url:'https://example.org/a.wav'}}}""");
    await music.search('song');
    final section = music.searchSections.single;
    expect(section.sourceId, music.dataPlugins.last.id);
    music.current = music.dataSong(
      section.pages.single.single,
      section.sourceId,
    );
    await music.loadLyrics();
    expect(music.lyrics.single.content, '歌词');
    await load("""export default {
manifest:{apiVersion:1,id:'alternate',name:'Alternate',version:'1',
providers:[{id:'tone',name:'Tone',capabilities:['lyrics.get']}]},
lyrics(){return {lines:[{startTimeMs:0,text:'备用歌词'}]}}}""");
    await music.loadLyrics();
    expect(music.lyrics.single.content, '歌词');
    await music.enableSource(music.dataPlugins.first, false);
    await music.loadLyrics();
    expect(music.lyrics.single.content, '备用歌词');
    await music.enableSource(music.dataPlugins.last, false);
    expect(music.selectedSource?.pluginId, 'audio');
    await music.loadLyrics();
    expect(music.lyrics, isEmpty);
  });
}
