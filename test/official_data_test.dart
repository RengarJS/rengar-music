import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _Http extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('官方插件独立管理，按分类补齐，详情、播放与歌词分别路由', () async {
    final dir = await Directory.systemTemp.createTemp('data_plugin_');
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var version = '1';
    var invalid = false;
    server.listen((req) async {
      req.response.write("""
export default {
 manifest:{apiVersion:1,id:'rengar.official.data',name:'Data',version:'$version',
 providers:[{id:'tone',name:'Tone',capabilities:['search','playlist.detail','discover','lyrics.get'${invalid ? ",'music.resolve'" : ""}],
 searchTypes:[{type:'song'},{type:'playlist'}]}]},
 search(ctx,p){return {items:[{id:'list',title:'official',identifiers:{songId:'0001'}}],nextCursor:p.cursor?undefined:'2'}},
 discover(){return {sections:[]}},
 playlistDetail(){return {items:[{id:'s',title:'track',qualities:['unknown']}]}},
 lyrics(ctx,p){return {lines:[{startTimeMs:0,text:p.id==='list'?p.identifiers.songId:'fallback'}]}},
 resolve(){}
}
""");
      await req.response.close();
    });
    final music = MusicController(
      player: _Player(),
      officialDataUrl: 'http://127.0.0.1:${server.port}/plugin',
    );
    addTearDown(music.dispose);
    await HttpOverrides.runWithHttpOverrides(() async {
      await music.installData((_) async => true);
      expect(music.sources, isEmpty);
      expect(music.selectedSource, isNull);
      expect(music.selectedProvider, 'tone');
      await music.search('test');
      expect(
        music.searchSections.first.pages.single.single['title'],
        'official',
      );
      await music.importSource(
        fileBytes: utf8.encode("""
export default {
 manifest:{apiVersion:1,id:'audio',name:'Audio',version:'1',
 providers:[{id:'tone',name:'Tone',capabilities:['search','lyrics.get','music.resolve']}]},
 search(){return {items:[{id:'s',title:'primary'}]}},
 lyrics(ctx,p){if(p.id==='error') throw Error('failed');return {lines:p.id==='s'?[]:[{startTimeMs:0,text:'primary'}]}},
 resolve(){}
}
"""),
        confirm: (_, _) async => true,
      );
      expect(music.discoverySource('tone'), music.officialData);
      await music.search('test');
      final song = music.searchSections.first;
      expect(song.pages.single.single['title'], 'primary');
      final list = music.searchSections.last;
      expect(list.sourceId, officialDataId);
      await music.loadSearchPage(list);
      expect(list.pages.length, 2);
      final entry = PlaylistEntry.fromPlugin(
        list.pages.first.single,
        list.sourceId,
      );
      final (tracks, _) = await music.playlistSongs(entry);
      expect(tracks.single.sourceId, music.selectedSource!.id);
      expect(tracks.single.qualities, isEmpty);
      for (final id in ['s', 'error', 'ok']) {
        music.current = Song(
          id: id,
          title: 'song',
          artist: '',
          source: 'tone',
          sourceId: tracks.single.sourceId,
        );
        await music.loadLyrics();
        expect(
          music.lyrics.single.content,
          id == 'ok' ? 'primary' : 'fallback',
        );
      }
      await music.enableData(false);
      expect(music.searchProviders.single.searchTypes.length, 1);
      expect(music.recommendationProviders, isEmpty);
      version = '2';
      invalid = true;
      await expectLater(
        music.installData((_) async => true),
        throwsFormatException,
      );
      expect(music.officialData!.version, '1');
      invalid = false;
      await music.installData((_) async => false);
      expect(music.officialData!.version, '1');
      await music.installData((_) async => true);
      expect(music.enabledData, isNull);
      await music.enableData(true);
      expect(music.enabledData!.version, '2');
      await music.removeSource(music.selectedSource!);
      await music.importSource(
        fileBytes: utf8.encode('''
export default {
 manifest:{apiVersion:1,id:'pure',name:'Pure',version:'1',
 providers:[{id:'tone',name:'Tone',capabilities:['music.resolve']}]},
 resolve(){}
}
'''),
        confirm: (_, _) async => true,
      );
      await music.search('test');
      expect(
        music.searchSections.every((s) => s.sourceId == officialDataId),
        isTrue,
      );
      final first = music.searchSections.first;
      music.current = music.dataSong(first.pages.single.single, first.sourceId);
      expect(music.current!.sourceId, music.selectedSource!.id);
      await music.loadLyrics();
      expect(music.lyrics.single.content, '0001');
      await music.uninstallData();
      expect(music.searchProviders, isEmpty);
      expect(music.officialData, isNull);
      expect(music.sources.length, 1);
    }, _Http());
  });
}
