import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/plugin_stream.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('预热的 WebView 只供首次操作使用', (tester) async {
    await CeruRuntime.prewarm();
    expect(CeruRuntime.debugHasPreparedWebView, isTrue);
    const plugin = """
exports.manifest = {id:'test.prewarm', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('test', {tracks:{search: async () => ({items:[{title:'可搜索'}]})}});
};
""";
    final items = await const CeruRuntime().search(
      script: plugin,
      providerId: 'test',
      query: '',
    );
    expect(items.single['title'], '可搜索');
    expect(CeruRuntime.debugHasPreparedWebView, isFalse);
  });

  testWidgets('通过隔离运行时加载兼容层并调用插件搜索', (tester) async {
    const plugin = '''
exports.manifest = {id:'test.plugin', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('test', {tracks:{search: async request => ({items:[{
    ref:{id:'42',providerId:'test',kind:'track'},title:request.query
  }]})}});
};
''';
    final items = await const CeruRuntime().search(
      script: plugin,
      providerId: 'test',
      query: '模拟搜索',
    );
    expect(items.single['title'], '模拟搜索');
  });

  testWidgets('WebView 可执行 WebAssembly 并通过受控桥接请求', (tester) async {
    const plugin = """
exports.manifest = {id:'test.wasm', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('test', {tracks:{search: async () => {
    const bytes = new Uint8Array([0,97,115,109,1,0,0,0,1,5,1,96,0,1,127,3,2,1,0,7,7,1,3,114,117,110,0,0,10,6,1,4,0,65,42,11]);
    const wasm = await WebAssembly.instantiate(bytes);
    const response = await ctx.http.request({url:'https://example.com'});
    let blocked = false;
    try { await fetch('https://example.com'); } catch (_) { blocked = true; }
    return {items:[{title:String(wasm.instance.exports.run()), body:response.body, blocked}]};
  }}});
};
""";
    final items = await const CeruRuntime(
      testResponse: {'status': 200, 'headers': {}, 'body': 'bridge'},
    ).search(script: plugin, providerId: 'test', query: '');
    expect(items.single['title'], '42');
    expect(items.single['body'], 'bridge');
    expect(items.single['blocked'], isTrue);
  });

  testWidgets('音源分段请求原样返回二进制音频', (tester) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 0-3/10')
        ..add([0, 255, 128, 65])
        ..close();
    });
    final plugin =
        """
exports.manifest = {id:'test.range', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('test', {tracks:{search: async () => {
    const {body, headers} = await ctx.http.request({
      url:'http://127.0.0.1:${server.port}/audio',
      headers:{Range:'bytes=0-3'}, responseType:'arraybuffer'
    });
    if (!(body instanceof ArrayBuffer)) throw new Error('Expected ArrayBuffer');
    return {items:[{title:headers['content-range'], bytes:Array.from(new Uint8Array(body))}]};
  }}});
};
""";
    final items = await const CeruRuntime().search(
      script: plugin,
      providerId: 'test',
      query: '',
    );
    expect(items.single['title'], 'bytes 0-3/10');
    expect(items.single['bytes'], [0, 255, 128, 65]);
  });

  testWidgets('取消正在执行的音源操作', (tester) async {
    const plugin = """
exports.manifest = {id:'test.cancel', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('test', {tracks:{resolve: async () => await new Promise(() => {})}});
};
""";
    final token = CeruCancellationToken();
    final pending = const CeruRuntime().resolve(
      script: plugin,
      providerId: 'test',
      resource: const {'id': '42'},
      cancellationToken: token,
    );
    final expectation = expectLater(
      pending,
      throwsA(isA<CeruOperationCancelled>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    token.cancel();
    await expectation;
  });

  testWidgets('SQ 播放按请求偏移调用插件并向播放器返回处理后的字节', (tester) async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((request) {
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 2-5/10')
        ..add([0, 255, 128, 65])
        ..close();
    });
    final plugin =
        """
exports.manifest = {id:'test.sq', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.streams.registerTransform('test', {seekable:true, create({offset,info}) {
    return {transform(bytes) {return bytes.map(b => b + offset + info.delta);}};
  }});
  ctx.providers.register('tx', {tracks:{resolve: async () => ({
    ok:true, url:'http://127.0.0.1:${upstream.port}/audio',
    stream:{transform:'test', contentType:'audio/flac', contentLength:10, info:{delta:1}}
  })}});
};
""";
    const runtime = CeruRuntime();
    final result = await runtime.resolve(
      script: plugin,
      providerId: 'tx',
      resource: const {'id': 'sq'},
      quality: 'flac',
      supportsStream: true,
    );
    final server = await PluginStreamServer.start(
      runtime.playbackStream(
        result['stream'],
        plugin,
        Uri.parse(result['url']),
        {},
      ),
    );
    addTearDown(server.close);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.getUrl(server.uri);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=2-5');
    final response = await request.close();
    expect(response.statusCode, 206);
    expect(await response.expand((chunk) => chunk).toList(), [3, 2, 131, 68]);
  });

  testWidgets('注册流处理器不影响搜索，拒绝缺少长度和类型的流', (tester) async {
    const plugin = """
exports.manifest = {id:'test.stream', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.streams.registerTransform('encrypted', {seekable:true, create() { return {transform(bytes) { return bytes; }}; }});
  ctx.providers.register('test', {tracks:{
    search: async () => ({items:[{title:'可搜索'}]}),
    resolve: async ref => ref.id === 'plain'
      ? {ok:true, url:'https://example.com/audio'}
      : {ok:true, url:'https://example.com/encrypted', stream:{transform:'encrypted'}}
  }});
};
""";
    const runtime = CeruRuntime();
    final items = await runtime.search(
      script: plugin,
      providerId: 'test',
      query: '',
    );
    expect(items.single['title'], '可搜索');
    final plain = await runtime.resolve(
      script: plugin,
      providerId: 'test',
      resource: const {'id': 'plain'},
    );
    expect(plain['url'], 'https://example.com/audio');
    await expectLater(
      runtime.resolve(
        script: plugin,
        providerId: 'test',
        resource: const {'id': 'encrypted'},
      ),
      throwsA(
        isA<CeruPluginException>().having(
          (error) => error.message,
          'message',
          contains('音频流处理'),
        ),
      ),
    );
  });

  testWidgets('音源激活可注册服务和流处理并加载推荐内容', (tester) async {
    const plugin = """
exports.manifest = {id:'test.services', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.streams.registerTransform('audio', {create() { return {transform: bytes => bytes}; }});
  ctx.services.register('lookup', {find: () => 'result'});
  ctx.providers.register('test', {
    tracks: {search: async () => ({items:[{title:'可搜索'}]})},
    playlists: {
      categories: async () => ({items:[{title:'分类'}]}),
      list: async () => ({items:[{title:'歌单'}]})
    },
    charts: {list: async () => ({items:[{title:'榜单'}]})}
  });
};
""";
    const runtime = CeruRuntime();
    final results = await Future.wait([
      runtime.playlistCategories(script: plugin, providerId: 'test'),
      runtime.playlistList(
        script: plugin,
        providerId: 'test',
        resource: const {},
      ),
      runtime.chartList(script: plugin, providerId: 'test'),
    ]);
    expect(results.map((result) => (result['items'] as List).single['title']), [
      '分类',
      '歌单',
      '榜单',
    ]);
    final search = await runtime.search(
      script: plugin,
      providerId: 'test',
      query: '',
    );
    expect(search.single['title'], '可搜索');
  });

  testWidgets('实际调用跨插件服务时明确提示不支持', (tester) async {
    const plugin = """
exports.manifest = {id:'test.consumer', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  await ctx.plugins.use('other', 'lookup');
};
""";
    await expectLater(
      const CeruRuntime().search(script: plugin, providerId: 'test', query: ''),
      throwsA(
        isA<CeruPluginException>().having(
          (error) => error.message,
          'message',
          contains('不支持插件间服务调用'),
        ),
      ),
    );
  });
}
