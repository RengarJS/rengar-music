import 'dart:async';
import 'plugin_browser.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _Http extends HttpOverrides {}

void main() {
  useBrowserPlugins();
  TestWidgetsFlutterBinding.ensureInitialized();
  test('数据插件独立管理，按分类补齐，详情、播放与歌词分别路由', () async {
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
    const pluginId = 'community.catalog';
    var id = pluginId;
    var updatePath = '/plugin';
    final slowSearch = Completer<void>();
    final requests = <String>[];
    String script() =>
        """
export default {
 manifest:{apiVersion:1,id:'$id',name:'Data',version:'$version',
 updateUrl:'http://127.0.0.1:${server.port}$updatePath',
 providers:[{id:'tone',name:'Tone',capabilities:['search','playlist.detail','discover','lyrics.get'${invalid ? ",'music.resolve'" : ""}],
 searchTypes:[{type:'song'},{type:'playlist'}]}]},
 search(ctx,p){
   if(p.query==='slow') return ctx.request({url:'http://127.0.0.1:${server.port}/slow'});
   return {items:[{id:'list',title:'official',identifiers:{songId:'0001'}}],nextCursor:p.cursor?undefined:'2'}},
 discover(){return {sections:[]}},
 playlistDetail(){return {items:[{id:'s',title:'track',qualities:['unknown']}]}},
 lyrics(ctx,p){return {lines:[{startTimeMs:0,text:p.id==='list'?p.identifiers.songId:'fallback'}]}},
 resolve(){}
}
""";
    server.listen((req) async {
      if (req.uri.path == '/slow') {
        if (!slowSearch.isCompleted) slowSearch.complete();
        return;
      }
      requests.add(req.uri.path);
      req.response.write(script());
      await req.response.close();
    });
    final music = MusicController(player: _Player());
    addTearDown(music.dispose);
    MusicSource data() => music.sources.singleWhere((s) => s.isData);
    String dataId() => data().id;
    await HttpOverrides.runWithHttpOverrides(() async {
      expect(
        await music.importSource(
          fileBytes: utf8.encode(script()),
          confirm: (_, current) async => current == null,
        ),
        SourceImportResult.imported,
      );
      expect(music.sources.single.isData, isTrue);
      expect(music.dataPlugins.single.pluginId, pluginId);
      expect(requests, isEmpty);
      expect(
        await music.importSource(
          url: 'http://127.0.0.1:${server.port}/plugin',
          confirm: (_, _) async => fail('同版本不应替换'),
        ),
        SourceImportResult.sameVersion,
      );
      expect(music.sources.single.isData, isTrue);
      expect(music.selectedSource, isNull);
      expect(music.selectedProvider, 'tone');
      final pending = music.search('slow');
      await slowSearch.future.timeout(const Duration(seconds: 5));
      final previous = music.searchSections;
      final replacement = music.search('test');
      await pending.timeout(const Duration(seconds: 2));
      expect(previous.every((s) => !s.loading && !s.failed), isTrue);
      await replacement;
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
      expect(music.discoverySource('tone'), data());
      await music.search('test');
      final song = music.searchSections.first;
      expect(song.pages.single.single['title'], 'primary');
      final list = music.searchSections.last;
      expect(list.sourceId, dataId());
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
      await music.enableSource(data(), false);
      expect(music.searchProviders.single.searchTypes.length, 1);
      expect(music.recommendationProviders, isEmpty);
      version = '2';
      invalid = true;
      await expectLater(
        music.updateSource(data(), confirm: (_) async => true),
        throwsFormatException,
      );
      expect(data().version, '1');
      invalid = false;
      id = 'other.data';
      await expectLater(
        music.updateSource(data(), confirm: (_) async => fail('标识不匹配')),
        throwsFormatException,
      );
      id = pluginId;
      version = 'invalid';
      await expectLater(
        music.updateSource(data(), confirm: (_) async => fail('版本无效')),
        throwsFormatException,
      );
      version = '2';
      expect(
        await music.updateSource(data(), confirm: (_) async => false),
        SourceUpdateResult.cancelled,
      );
      expect(data().version, '1');
      await expectLater(
        music.updateSource(
          data(),
          confirm: (_) async {
            await music.enableSource(data(), true);
            return true;
          },
        ),
        throwsFormatException,
      );
      expect(data().version, '1');
      await music.enableSource(data(), false);
      updatePath = '/latest';
      expect(
        await music.updateSource(data(), confirm: (_) async => true),
        SourceUpdateResult.updated,
      );
      expect(requests.last, '/plugin');
      expect(music.dataPlugins, isEmpty);
      await music.enableSource(data(), true);
      expect(music.dataPlugins.single.version, '2');
      version = '3';
      expect(
        await music.updateSource(data(), confirm: (_) async => true),
        SourceUpdateResult.updated,
      );
      expect(requests.last, '/latest');
      expect(
        await music.updateSource(data(), confirm: (_) async => fail('无新版本')),
        SourceUpdateResult.upToDate,
      );
      await music.removeSource(music.selectedSource!);
      await music.importSource(
        fileBytes: utf8.encode('''
export default {
 manifest:{apiVersion:1,id:'pure',name:'Pure',version:'1',
 providers:[{id:'tone',name:'Tone',capabilities:['music.resolve'],
 qualities:[{id:'128k',name:'标准'},{id:'sq',name:'自定义无损',sourceId:'flac'},{id:'hr',name:'高清',sourceId:'hires'}]}]},
 resolve(ctx,p){return {url:'https://example.org/'+p.quality}}
}
'''),
        confirm: (_, _) async => true,
      );
      Song track(List<String> ids, String origin) => music.dataSong({
        'id': 'q',
        'provider': 'tone',
        'title': 'test',
        'qualities': ids,
      }, origin);
      final mapped = track(['flac', '128k', 'other'], dataId());
      expect(music.canDownloadSong(mapped), isTrue);
      expect(music.canDownloadSong(track(['sq'], dataId())), isFalse);
      final options = music.downloadQualitiesForSong(mapped);
      expect(options.qualities, ['128k', 'sq']);
      expect(options.preferred, 'sq');
      expect(music.qualityName(mapped, 'sq'), '自定义无损');
      final resolved = await music.runtime.resolve(
        script: await File('${dir.path}/plugins/${mapped.sourceId}.js')
            .readAsString(),
        providerId: mapped.source,
        id: mapped.id,
        quality: options.preferred,
      );
      expect(resolved['url'], 'https://example.org/sq');
      final saved = LocalPlaylist(id: 'p', name: 'test', songs: [mapped]);
      final restored = LocalPlaylist.fromJson(saved.toJson()).songs.single;
      expect(
        music.downloadQualitiesForSong(restored).qualities,
        options.qualities,
      );
      expect(music.downloadQualitiesForSong(track([], dataId())).qualities, [
        '128k',
        'sq',
        'hr',
      ]);
      final mismatch = music.downloadQualitiesForSong(track(['sq'], dataId()));
      expect(mismatch.noMatch, isTrue);
      expect(mismatch.qualities, isEmpty);
      expect(
        music
            .downloadQualitiesForSong(track(['sq'], music.selectedSource!.id))
            .qualities,
        ['sq'],
      );
      await music.search('test');
      expect(music.searchSections.every((s) => s.sourceId == dataId()), isTrue);
      final first = music.searchSections.first;
      music.current = music.dataSong(first.pages.single.single, first.sourceId);
      expect(music.current!.sourceId, music.selectedSource!.id);
      await music.loadLyrics();
      expect(music.lyrics.single.content, '0001');
      final otherPlatform = script()
          .replaceFirst("id:'tone'", "id:'other'")
          .replaceFirst("version:'3'", "version:'4'");
      Future<SourceImportResult> replaceData() => music.importSource(
        fileBytes: utf8.encode(otherPlatform),
        confirm: (_, _) async => true,
      );
      await expectLater(replaceData(), throwsFormatException);
      expect(music.dataPlugins.single.version, '3');
      await expectLater(
        music.enableSource(data(), false),
        throwsFormatException,
      );
      await expectLater(music.removeSource(data()), throwsFormatException);
      final pure = music.selectedSource!;
      await music.enableSource(pure, false);
      expect(music.canDownloadSong(mapped), isFalse);
      expect(music.canPlaySong(mapped), isFalse);
      expect(music.dataSource(pure.id), isNull);
      await music.selectSource(pure);
      expect(music.selectedSource, isNull);
      expect(await replaceData(), SourceImportResult.replaced);
      expect(music.dataPlugins.single.platforms.single.id, 'other');
      await expectLater(music.enableSource(pure, true), throwsFormatException);
      await music.removeSource(data());
      await expectLater(music.enableSource(pure, true), throwsFormatException);
      expect(music.selectedSource, isNull);
      expect(music.searchProviders, isEmpty);
      expect(music.sources.any((s) => s.isData), isFalse);
      expect(music.sources.length, 1);
      expect(
        await music.importSource(
          url: 'http://127.0.0.1:${server.port}/plugin',
          confirm: (_, _) async => true,
        ),
        SourceImportResult.imported,
      );
      expect(music.selectedSource, isNull);
      await music.enableSource(pure, true);
      expect(music.selectedSource, pure);
      version = '2';
      expect(
        await music.importSource(
          fileBytes: utf8.encode(script()),
          confirm: (next, current) async {
            expect(current!.version, '3');
            expect(next.version, '2');
            return true;
          },
        ),
        SourceImportResult.replaced,
      );
      version = '4';
      expect(
        await music.importSource(
          fileBytes: utf8.encode(
            script().replaceFirst(
              "updateUrl:'http://127.0.0.1:${server.port}$updatePath',",
              '',
            ),
          ),
          confirm: (_, _) async => true,
        ),
        SourceImportResult.replaced,
      );
      await expectLater(
        music.updateSource(data(), confirm: (_) async => true),
        throwsFormatException,
      );
    }, _Http());
  });
}
