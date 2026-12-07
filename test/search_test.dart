import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

import 'dart:io';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('插件并发请求超过上限时排队，搜索结果不会丢失', () async {
    const plugin = '''
exports.manifest = {id:'test.plugin', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('fixture', {tracks:{search: async request => {
    const responses = await Promise.all(Array.from({length: 20}, (_, i) =>
      ctx.http.request({url: 'https://example.com/song/' + i})));
    return {items: responses.map((response, i) => ({
      ref: {id: String(i), providerId: 'fixture', kind: 'track'},
      title: request.query + i
    }))};
  }}});
};
''';
    const runtime = CeruRuntime(
      testResponse: {
        'status': 200,
        'headers': <String, String>{},
        'body': '{}',
      },
    );
    final items = await runtime.search(
      script: plugin,
      providerId: 'fixture',
      query: '歌曲',
    );
    expect(items, hasLength(20));
    expect(items.last['title'], '歌曲19');
  });

  test('插件搜索返回标准化歌曲，并保留资源引用', () async {
    const plugin = '''
exports.manifest = {id:'test.plugin', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('fixture', {tracks:{search: async request => ({items:[{
    ref:{id:'42',providerId:'fixture',kind:'track'},title:request.query,
    metadata:{artists:['歌手'], album:{title:'专辑'}}
  }]})}});
};
''';
    final items = await CeruRuntime().search(
      script: plugin,
      providerId: 'fixture',
      query: '歌曲 & 歌手',
    );
    final song = Song.fromCeru(items.single);
    expect(song.title, '歌曲 & 歌手');
    expect(song.id, '42');
    expect(song.artist, '歌手');
    expect(song.source, 'fixture');
  });

  test('单曲搜索透传游标并保留下一页游标', () async {
    const plugin = """
exports.manifest = {id:'test.plugin', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('fixture', {tracks:{search: async request => ({
    items:[{ref:{id:request.cursor || 'first',providerId:'fixture',kind:'track'},title:request.query}],
    ...(request.cursor ? {} : {nextCursor:'opaque-token'})
  })}});
};
""";
    const runtime = CeruRuntime();
    final first = await runtime.searchPage(
      script: plugin,
      providerId: 'fixture',
      query: '歌',
    );
    expect(first['nextCursor'], 'opaque-token');
    final second = await runtime.searchPage(
      script: plugin,
      providerId: 'fixture',
      query: '歌',
      cursor: first['nextCursor'] as String,
    );
    expect((second['items'] as List).single['ref']['id'], 'opaque-token');
    expect(second['nextCursor'], isNull);
  });

  test('歌单搜索保留资源归属和封面', () async {
    const plugin = """
exports.manifest = {id:'test.plugin', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('mix', {playlists:{search: async request => ({items:[{
    ref:{id:'p1',providerId:'wy',kind:'playlist'},title:request.query,
    playlist:{artworkUrl:'https://example.com/cover.jpg'}
  }]})}});
};
""";
    final page = await const CeruRuntime().searchPlaylists(
      script: plugin,
      providerId: 'mix',
      query: '歌单',
    );
    final entry = PlaylistEntry.fromCeru(
      Map<String, dynamic>.from((page['items'] as List).single),
      'source',
    );
    expect(entry.title, '歌单');
    expect(entry.ref['providerId'], 'wy');
    expect(entry.sourceId, 'source');
    expect(entry.artwork, 'https://example.com/cover.jpg');
  });

  test('实际插件使用模拟网络响应搜索', () async {
    final file = File('cr3-music-source.js');
    if (!await file.exists()) return;
    const runtime = CeruRuntime(
      testResponse: {
        'status': 200,
        'headers': <String, String>{},
        'body': '{"error_code":0,"data":{"total":1,"lists":[{"Audioid":123,"FileHash":"abcd","SongName":"测试歌曲","Singers":[{"name":"测试歌手"}],"AlbumName":"专辑","AlbumID":1,"Duration":120}]}}',
      },
    );
    final results = await runtime.search(
      script: await file.readAsString(),
      providerId: 'kg',
      query: '测试',
    );
    expect(results.single['title'], '测试歌曲');
    final resolved =
        await const CeruRuntime(
          testResponse: {
            'status': 200,
            'headers': <String, String>{},
            'body': '{"code":0,"url":"http://example.com/song.mp3"}',
          },
        ).resolve(
          script: await file.readAsString(),
          providerId: 'kg',
          resource: Map<String, dynamic>.from(results.single['ref'] as Map),
        );
    expect(resolved['ok'], isTrue);
    expect(resolved['url'], 'http://example.com/song.mp3');
  });
}
