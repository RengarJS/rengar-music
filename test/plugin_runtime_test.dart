import 'plugin_browser.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';

void main() {
  useBrowserPlugins();
  final example = File('examples/plugin.js').readAsStringSync();
  const runtime = PluginRuntime();
  test('多标识随歌曲保存、切换音源并传递给播放插件，缺省时兼容旧参数', () async {
    const script = '''
export default {
 manifest:{apiVersion:1,id:'test',name:'test',version:'1',
 providers:[{id:'tx',name:'test',capabilities:['search','music.resolve']}]},
 search(ctx,p){return {items:[{id:'mid',title:'track',
 identifiers:{songId:p.query==='bad'?123:'00123',mediaMid:'media'}}]}},
 resolve(ctx,p){return {url:'https://example.org/'+('identifiers' in p?p.identifiers.songId:p.id)}}
}
''';
    final page = await runtime.search(
      script: script,
      providerId: 'tx',
      query: 'ok',
    );
    final song = Song.fromPlugin(
      page['items'][0],
      sourceId: 'data',
    ).withPlaybackSource('music').withSourcePluginId('test').withCover(null);
    final playlist = LocalPlaylist(id: '1', name: 'test', songs: [song]);
    final restored = LocalPlaylist.fromJson(
      jsonDecode(jsonEncode(playlist.toJson())),
    ).songs.single;
    expect(restored.identifiers, {'songId': '00123', 'mediaMid': 'media'});
    expect(restored.id, 'mid');
    for (final identifiers in [
      restored.identifiers,
      const <String, String>{},
    ]) {
      final result = await runtime.resolve(
        script: script,
        providerId: 'tx',
        id: restored.id,
        identifiers: identifiers,
      );
      expect(
        result['url'],
        identifiers.isEmpty
            ? 'https://example.org/mid'
            : 'https://example.org/00123',
      );
    }
    await expectLater(
      runtime.search(script: script, providerId: 'tx', query: 'bad'),
      throwsA(isA<PluginException>()),
    );
  });
  test('歌单列表大屏传 18 条，手机传 12 条', () async {
    final script = example.replaceFirst(
      "nextCursor: '2'",
      "nextCursor: String(pageSize)",
    );
    for (final large in [false, true]) {
      final page = await PluginRuntime(largePages: large)
          .playlistList(script: script, providerId: 'tone', category: 'hot');
      expect(page['nextCursor'], large ? '18' : '12');
    }
  });
  test('全部歌单分页支持单平台和聚合、校验分页游标', () async {
    for (final provider in ['tone', null]) {
      final first = await runtime.playlistList(
        script: example,
        providerId: provider,
        category: 'hot',
      );
      expect(first['items'][0]['provider'], 'tone');
      expect(first['nextCursor'], '2');
      final last = await runtime.playlistList(
        script: example,
        providerId: provider,
        category: 'hot',
        cursor: first['nextCursor'] as String,
      );
      expect(last['items'][0]['id'], 'demo-next');
      expect(last['nextCursor'], isNull);
    }
    await expectLater(
      runtime.playlistList(
        script: example.replaceFirst("nextCursor: '2'", "nextCursor: 'same'"),
        providerId: 'tone',
        category: 'hot',
        cursor: 'same',
      ),
      throwsA(isA<PluginException>()),
    );
    await expectLater(
      runtime.playlistList(
        script: example.replaceAll("'playlist.list',", ''),
        providerId: 'tone',
        category: 'hot',
      ),
      throwsA(isA<PluginException>()),
    );
  });
  test('二进制音频处理使用 Base64 和独立字节偏移', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.add([0, 1, 254, 255]);
      await request.response.close();
    });
    final script =
        '''
export default {
  manifest:{apiVersion:1,id:'stream',name:'Stream',version:'1',providers:[
    {id:'tone',name:'Tone',capabilities:['music.resolve','audio.transform']}]},
  async resolve(ctx) {
    const r=await ctx.request({url:'http://127.0.0.1:${server.port}/audio',responseType:'base64'});
    if(r.body!=='AAH+/w==') throw Error('invalid binary');
    return {url:'http://127.0.0.1:${server.port}/audio',stream:{contentLength:4,contentType:'audio/flac',info:{key:1}}};
  },
  transformAudio(ctx,{offset,info,data}) {
    if(offset!==8||info.key!==1||data!=='AAH+/w==')throw Error('invalid transform');
    return {data:'AQD//g=='};
  }
}''';
    final resolved = await runtime.resolve(
      script: script,
      providerId: 'tone',
      id: 'audio',
    );
    expect(resolved['stream']['contentLength'], 4);
    expect(
      await runtime.transformAudio(
        script: script,
        providerId: 'tone',
        info: {'key': 1},
        offset: 8,
        bytes: [0, 1, 254, 255],
      ),
      [1, 0, 255, 254],
    );
  });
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

  test('检查协议版本、方法、平台和模块执行限制', () async {
    expect(
      (await PluginEngine.inspect(example)).providers.single.canResolve,
      isTrue,
    );
    for (final script in [
      '{}',
      'export default {}',
      example.replaceFirst("name: '练习曲',", ''),
      example.replaceFirst("type: 'practice'", "type: 'song'"),
      example.replaceFirst('apiVersion: 1', 'apiVersion: 2'),
      example.replaceFirst('async resolve', 'async missing'),
      example.replaceFirst("id: 'tone'", "id: 'bad/path'"),
      "import x from './other.js'; export default x",
      "while(true){}",
    ]) {
      await expectLater(PluginEngine.inspect(script), throwsFormatException);
    }
  });
  test('拒绝声明旧发现能力的插件', () async {
    for (final (capability, method) in [
      ('playlist.categories', 'playlistCategories'),
      ('rank.list', 'rankList'),
    ]) {
      final script = example
          .replaceFirst("'discover'", "'$capability'")
          .replaceFirst('  discover(ctx, { provider })', '  $method()');
      await expectLater(PluginEngine.inspect(script), throwsFormatException);
    }
  });
  test('聚合能力持久化，调用省略平台且资源必须指定真实平台', () async {
    final manifest = await PluginEngine.inspect(example);
    final source = MusicSource.fromJson(
      MusicSource(
        id: 'demo',
        name: manifest.name,
        version: manifest.version,
        author: manifest.author,
        pluginId: manifest.id,
        platforms: manifest.providers,
        aggregate: manifest.aggregate,
      ).toJson(),
    );
    expect(source.aggregate?.canDiscover, isTrue);
    expect(source.aggregate?.searchTypes.map((type) => type.type), [
      'song',
      'playlist',
    ]);
    expect(source.platforms.single.id, 'tone');

    final script = example
        .replaceFirst(
          'search(ctx, { type, query }) {',
          "search(ctx, params) { if ('provider' in params) throw Error(); const { type, query } = params;",
        )
        .replaceFirst(
          '  discover(ctx, { provider }) {',
          "  discover(ctx, params) { if ('provider' in params) throw Error(); const { provider } = params;",
        );
    final page = await runtime.search(script: script, query: '440');
    expect(page['items'].single['provider'], 'tone');
    final discovery = await runtime.discover(script: script);
    expect(
      discovery['sections'][1]['children'][0]['children'][0]['provider'],
      'tone',
    );
    for (final invalid in [
      script.replaceFirst("provider: 'tone',", ''),
      script.replaceFirst("provider: 'tone',", "provider: 'aggregate',"),
      script.replaceFirst('aggregate: {', 'ignored: {'),
    ]) {
      await expectLater(
        runtime.search(script: invalid, query: '440'),
        throwsA(isA<PluginException>()),
      );
    }
    await expectLater(
      runtime.resolve(script: script, providerId: 'aggregate', id: 'a4'),
      throwsA(isA<PluginException>()),
    );
    final conflicting = example.replaceAll("'tone'", "'aggregate'");
    await expectLater(PluginEngine.inspect(conflicting), throwsFormatException);
    final legacy = conflicting.replaceFirst('aggregate: {', 'ignored: {');
    expect((await PluginEngine.inspect(legacy)).aggregate, isNull);
    final legacyResult = await runtime.search(
      script: legacy,
      providerId: 'aggregate',
      query: '440',
    );
    expect(legacyResult['items'].single['provider'], 'aggregate');
  });

  test('聚合调用并行请求超过单平台额度', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var active = 0, peak = 0, count = 0;
    server.listen((request) async {
      count++;
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      request.response.write('ok');
      await request.response.close();
      active--;
    });
    final script = example.replaceFirst(
      'search(ctx, { type, query }) {',
      '''async search(ctx, { type, query }) {
        await Promise.all(Array.from({ length: 20 }, () =>
          ctx.request({ url: 'http://127.0.0.1:${server.port}/search' })));
      ''',
    );
    expect(
      (await runtime.search(script: script, query: '440'))['items'],
      hasLength(1),
    );
    expect(count, 20);
    expect(peak, greaterThan(1));
    expect(peak, lessThanOrEqualTo(16));
    await expectLater(
      runtime.search(script: script, query: '440', providerId: 'tone'),
      throwsA(isA<PluginException>()),
    );
  });
  test('示例插件支持全部六种调用', () async {
    const provider = 'tone';
    final types = (await PluginEngine.inspect(example))
        .providers
        .single
        .searchTypes;
    expect(types.where((t) => t.fromSongs).map((t) => t.type), [
      'artist',
      'album',
    ]);
    expect(types.last.name, '练习曲');
    expect(types.last.paginated, isFalse);
    for (final type in ['unknown', 'practice', 'artist', 'album']) {
      await expectLater(
        runtime.search(
          script: example,
          providerId: provider,
          query: '440',
          type: type,
          cursor: '2',
        ),
        throwsA(isA<PluginException>()),
      );
    }
    final result = await runtime.search(
      script: example,
      providerId: provider,
      query: '440',
    );
    expect(result['items'].single['provider'], 'tone');
    expect(
      (await runtime.search(
        type: 'playlist',
        script: example,
        providerId: provider,
        query: '音高',
      ))['items'],
      hasLength(1),
    );
    final discovery = await runtime.discover(
      script: example,
      providerId: provider,
    );
    final sections = discovery['sections'] as List;
    expect(sections.map((section) => section['id']), [
      'recommend',
      'charts',
      'songs',
    ]);
    expect(sections.first['children'][0]['children'][0]['trackCount'], 1);
    expect(sections.first['children'][0]['children'][0]['provider'], provider);
    expect(sections[1]['children'][0]['kind'], 'rank');
    expect(sections[2]['children'][0]['kind'], 'song');
    expect(
      (await runtime.playlistGet(
        script: example,
        providerId: provider,
        id: 'demo',
      ))['items'][0]['id'],
      'a4',
    );
    expect(
      (await runtime.chartTracks(
        script: example,
        providerId: provider,
        id: 'top',
      ))['items'][0]['title'],
      '440 Hz',
    );
    expect(
      (await runtime.resolve(
        script: example,
        providerId: provider,
        id: 'a4',
        quality: 'wav',
      ))['url'],
      'https://example.org/tone.wav',
    );
    expect(
      (await runtime.lyrics(
        script: example,
        providerId: provider,
        id: 'a4',
      ))['lines'],
      hasLength(2),
    );
  });
  test('发现数据树拒绝无效分类、资源和能力', () async {
    for (final script in [
      example.replaceFirst("id: 'recommend'", "id: ''"),
      example.replaceFirst("kind: 'rank'", "kind: 'unknown'"),
      example.replaceFirst(
        "kind: 'song', ...song",
        "kind: 'song', ...song, provider: 'unknown'",
      ),
      example.replaceFirst("'rank.detail',", ''),
      example.replaceFirst(
        "id: 'practice', title: '练习'",
        "id: 'hot', title: '练习'",
      ),
    ]) {
      await expectLater(
        runtime.discover(script: script, providerId: 'tone'),
        throwsA(isA<PluginException>()),
      );
    }
  });
  test('JS 自定义请求和数据转换、能力校验、取消', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((request) async {
      requests.add(request.method);
      expect(request.headers.value('X-Test'), 'demo');
      expect(jsonDecode(await utf8.decoder.bind(request).join()), {
        'keyword': '白',
        'page': 'a',
      });
      request.response.add(utf8.encode(jsonEncode({'name': '白噪声'})));
      await request.response.close();
    });
    final script =
        '''
const key='demo'
export default {
 manifest:{apiVersion:1,id:'example',name:'Test',version:'1',providers:[
 {id:'tone',name:'Test',capabilities:['search','music.resolve']}]},
 async search(ctx,{query,cursor}) {
   const r=await ctx.request({url:'http://127.0.0.1:${server.port}/custom',method:'POST',headers:{'X-Test':key},body:JSON.stringify({keyword:query,page:cursor})})
   return {items:[{id:'x',title:JSON.parse(r.body).name,artists:['示例']}],nextCursor:'b'}
 },
 resolve(ctx,{id,quality}){
   if(id==='bad') return {stream:{}}
   return {url:'https://example.org/'+id+'.'+quality}
 }
}
''';
    final page = await runtime.search(
      script: script,
      providerId: 'tone',
      query: '白',
      cursor: 'a',
    );
    expect(page['nextCursor'], 'b');
    final song = Song.fromPlugin(page['items'][0], sourceId: 'example');
    expect(song.title, '白噪声');
    expect(song.artist, '示例');
    final result = await runtime.resolve(
      script: script,
      providerId: song.source,
      id: song.id,
      quality: 'wav',
    );
    expect(result['url'], 'https://example.org/x.wav');
    await expectLater(
      runtime.resolve(script: script, providerId: 'tone', id: 'bad'),
      throwsA(isA<PluginException>()),
    );
    await expectLater(
      runtime.search(script: script, providerId: 'unknown', query: 'x'),
      throwsFormatException,
    );
    await expectLater(
      runtime.lyrics(script: script, providerId: 'tone', id: song.id),
      throwsFormatException,
    );
    await expectLater(
      runtime.resolve(
        script: script,
        providerId: 'tone',
        id: song.id,
        cancellationToken: PluginCancellationToken()..cancel(),
      ),
      throwsA(isA<PluginOperationCancelled>()),
    );
    expect(requests, ['POST']);
  });
  test('调用中取消会停止等待网络响应', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final started = Completer<void>();
    server.listen((request) {
      started.complete();
    });
    final token = PluginCancellationToken();
    final script = example.replaceFirst(
      "return { url: 'https://example.org/tone.wav' }",
      "return await ctx.request({url:'http://127.0.0.1:${server.port}/slow'})",
    );
    final pending = runtime.resolve(
      script: script,
      providerId: 'tone',
      id: 'a4',
      cancellationToken: token,
    );
    await started.future.timeout(const Duration(seconds: 5));
    token.cancel();
    await expectLater(pending, throwsA(isA<PluginOperationCancelled>()));
  });
  test('无效数据、脚本异常和本地文件请求均拒绝', () async {
    for (final code in [
      "return {items:[{title:'缺少编号'}]}",
      "return {items:[{id:'x',title:'测试',provider:'unknown'}]}",
      "return ctx.request({url:'file:///tmp/song'})",
      "throw new Error('private')",
      "return new Promise(()=>{})",
    ]) {
      final script = example.replaceFirst(
        'search(ctx, { type, query }) {',
        'search(ctx, { type, query }) { $code;',
      );
      await expectLater(
        runtime.search(script: script, providerId: 'tone', query: '440'),
        throwsA(
          isA<PluginException>().having(
            (e) => e.message,
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    }
  });
  test('流式音频处理器复用单个 Worker、支持并发排队并在异常后重建', () async {
    const script = '''
let calls = 0;
export default {
  manifest:{apiVersion:1,id:'stream-reuse',name:'StreamReuse',version:'1',providers:[
    {id:'tone',name:'Tone',capabilities:['audio.transform']}]},
  transformAudio(ctx, { offset, info, data }) {
    calls++;
    if (offset === 999) throw new Error('boom');
    const raw = Uint8Array.from(atob(data), c => c.charCodeAt(0));
    const out = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) {
      out[i] = (raw[i] ^ ((offset + i) & 255) ^ info.mask) & 255;
    }
    out[0] = calls & 255;
    let bin = '';
    for (let i = 0; i < out.length; i++) bin += String.fromCharCode(out[i]);
    return { data: btoa(bin) };
  }
}''';
    final create = PluginEngine.createWebView;
    var opens = 0;
    PluginEngine.createWebView = () {
      opens++;
      return create();
    };
    addTearDown(() => PluginEngine.createWebView = create);
    final transformer = runtime.openAudioTransform(
      script: script,
      providerId: 'tone',
      info: {'mask': 0x55},
    );
    addTearDown(transformer.close);
    expect(opens, 1);
    final token = PluginCancellationToken();
    final results = await Future.wait([
      transformer.transform(0, [10, 20, 30, 40], token),
      transformer.transform(4, [50, 60, 70, 80], token),
      transformer.transform(8, [90, 100, 110, 120], token),
    ]);
    // All three calls ran sequentially inside the same Worker instance.
    expect(results.map((r) => r.first).toList(), [1, 2, 3]);
    expect(results[0][1], 20 ^ 1 ^ 0x55);
    expect(results[1][1], 60 ^ 5 ^ 0x55);
    expect(results[2][1], 100 ^ 9 ^ 0x55);

    // An error discards the broken Worker and the next call creates a fresh one.
    await expectLater(
      transformer.transform(999, [1, 2], token),
      throwsA(isA<PluginException>()),
    );
    final recovered = await transformer.transform(0, [10, 20], token);
    expect(recovered.first, 1);
    expect(opens, 2);

    await transformer.close();
    await expectLater(
      transformer.transform(0, [1, 2], token),
      throwsA(isA<PluginOperationCancelled>()),
    );
  });
  test('聚合批量恢复在部分请求失败时仍返回有效结果', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/fail') {
        request.response.statusCode = 200;
        await request.response.detachSocket().then((s) => s.destroy());
        return;
      }
      request.response.write(request.uri.path.substring(1));
      await request.response.close();
    });
    final script = example.replaceFirst(
      'search(ctx, { type, query }) {',
      '''async search(ctx, { type, query }) {
        const settled = await Promise.allSettled([
          ctx.request({ url: 'http://127.0.0.1:${server.port}/ok1' }),
          ctx.request({ url: 'http://127.0.0.1:${server.port}/fail' }),
          ctx.request({ url: 'http://127.0.0.1:${server.port}/ok2' }),
        ]);
        const title = settled.map(s => s.status === 'fulfilled' ? s.value.body : 'err').join(',');
        return { items: [{ id: 'batch', title, provider: 'tone' }] };
      ''',
    );
    final page = await runtime.search(script: script, query: 'q');
    expect(page['items'].single['title'], 'ok1,err,ok2');
  });
  test('同脚本连续调用复用空闲 Worker，异常、取消或切换脚本后重建', () async {
    PluginEngine.clearIdleState();
    addTearDown(PluginEngine.clearIdleState);
    const scriptA = '''
let calls = 0;
export default {
  manifest:{apiVersion:1,id:'pool-a',name:'PoolA',version:'1',providers:[
    {id:'tone',name:'Tone',capabilities:['search']}]},
  async search(ctx, { query }) {
    calls++;
    if (query === 'boom') throw new Error('boom');
    if (query === 'hang') return new Promise(() => {});
    return { items: [{ id: String(calls), title: query + ':' + calls }] };
  }
}''';
    final scriptB = scriptA.replaceFirst("id:'pool-a'", "id:'pool-b'");
    final create = PluginEngine.createWebView;
    var opens = 0;
    PluginEngine.createWebView = () {
      opens++;
      return create();
    };
    addTearDown(() => PluginEngine.createWebView = create);

    final first = await runtime.search(
      script: scriptA,
      providerId: 'tone',
      query: 'one',
    );
    final second = await runtime.search(
      script: scriptA,
      providerId: 'tone',
      query: 'two',
    );
    expect(first['items'][0]['title'], 'one:1');
    expect(second['items'][0]['title'], 'two:2');
    expect(opens, 1);

    // An error discards the broken Worker so the next call opens a fresh one.
    await expectLater(
      runtime.search(script: scriptA, providerId: 'tone', query: 'boom'),
      throwsA(isA<PluginException>()),
    );
    final afterError = await runtime.search(
      script: scriptA,
      providerId: 'tone',
      query: 'ok',
    );
    expect(afterError['items'][0]['title'], 'ok:1');
    expect(opens, 2);

    // Cancelling an in-flight call discards its Worker.
    final cancelToken = PluginCancellationToken();
    final hanging = runtime.search(
      script: scriptA,
      providerId: 'tone',
      query: 'hang',
      cancellationToken: cancelToken,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    cancelToken.cancel();
    await expectLater(hanging, throwsA(isA<PluginOperationCancelled>()));
    final afterCancel = await runtime.search(
      script: scriptA,
      providerId: 'tone',
      query: 'again',
    );
    expect(afterCancel['items'][0]['title'], 'again:1');
    expect(opens, 3);

    // Switching to another script evicts the old idle Worker and opens a new one.
    final other = await runtime.search(
      script: scriptB,
      providerId: 'tone',
      query: 'b',
    );
    expect(other['items'][0]['title'], 'b:1');
    expect(opens, 4);
  });
}
