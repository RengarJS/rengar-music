import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

import 'dart:io';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
            'body': '{"code":0,"url":"https://example.com/song.mp3"}',
          },
        ).resolve(
          script: await file.readAsString(),
          providerId: 'kg',
          resource: Map<String, dynamic>.from(results.single['ref'] as Map),
        );
    expect(resolved['ok'], isTrue);
    expect(resolved['url'], 'https://example.com/song.mp3');
  });
}
