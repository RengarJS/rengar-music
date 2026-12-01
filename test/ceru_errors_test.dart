import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const plugin = '''
exports.manifest = {id:'test', version:'1'};
exports.activate = async ctx => ctx.providers.register('test', {
  tracks: {
    search: async () => { throw new Error('测试接口错误'); },
    resolve: async () => ({ok:false, error:{code:'RATE_LIMITED'}})
  }
});
''';

  test('没有指定字符集的 JSON 请求体按 UTF-8 发送中文', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = _RealHttpOverrides().createHttpClient(null);
    addTearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });
    const body = '{"query":"周深"}';
    final received = Completer<(List<int>, String?)>();
    server.listen((request) async {
      final bytes = await request.fold<List<int>>([], (all, chunk) {
        all.addAll(chunk);
        return all;
      });
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      received.complete((bytes, request.headers.value('content-type')));
    });
    final request = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    );
    request.headers.set('content-type', 'application/json');
    writeCeruRequestBody(request, body);
    final response = await request.close();
    await response.drain<void>();
    final (bytes, contentType) = await received.future;
    expect(bytes, utf8.encode(body));
    expect(contentType, 'application/json');
  });

  test('请求显式指定字符集时保留原有编码', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = _RealHttpOverrides().createHttpClient(null);
    addTearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });
    final received = Completer<List<int>>();
    server.listen((request) async {
      final bytes = await request.fold<List<int>>([], (all, chunk) {
        all.addAll(chunk);
        return all;
      });
      await request.response.close();
      received.complete(bytes);
    });
    final request = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    );
    request.headers.set('content-type', 'text/plain; charset=iso-8859-1');
    writeCeruRequestBody(request, 'café');
    final response = await request.close();
    await response.drain<void>();
    expect(await received.future, latin1.encode('café'));
  });

  test('插件异常只报告一次并保留错误信息', () async {
    final errors = <String>[];
    final subscription = CeruRuntime.errors.listen(errors.add);
    addTearDown(subscription.cancel);

    await expectLater(
      const CeruRuntime().search(
        script: plugin,
        providerId: 'test',
        query: 'a',
      ),
      throwsA(isA<CeruPluginException>()),
    );
    expect(errors, ['测试接口错误']);
  });

  test('内网地址被拒绝时报告原因且不发起请求', () async {
    const localPlugin = '''
exports.manifest = {id:'test', version:'1'};
exports.activate = async ctx => ctx.providers.register('test', {
  tracks: {search: async () => {
    await ctx.http.request({url:'http://127.0.0.1:1/'});
    return {items:[]};
  }}
});
''';
    final errors = <String>[];
    final subscription = CeruRuntime.errors.listen(errors.add);
    addTearDown(subscription.cancel);

    await expectLater(
      const CeruRuntime().search(
        script: localPlugin,
        providerId: 'test',
        query: 'a',
      ),
      throwsA(isA<CeruPluginException>()),
    );
    expect(errors, ['音源地址解析为空或包含内网地址，请检查 DNS 或代理']);
  });

  test('未分类的请求错误显示阶段与类型，不泄露地址', () async {
    const invalidPlugin = '''
exports.manifest = {id:'test', version:'1'};
exports.activate = async ctx => ctx.providers.register('test', {
  tracks: {search: async () => {
    await ctx.http.request({url:'https://example.com/?secret=private', method:'PUT'});
    return {items:[]};
  }}
});
''';
    final errors = <String>[];
    final subscription = CeruRuntime.errors.listen(errors.add);
    addTearDown(subscription.cancel);

    await expectLater(
      const CeruRuntime().search(
        script: invalidPlugin,
        providerId: 'test',
        query: 'a',
      ),
      throwsA(isA<CeruPluginException>()),
    );
    expect(errors, ['网络请求失败 [诊断2：准备请求，FormatException]']);
  });

  test('标准播放错误也会报告，但保留原始结果', () async {
    final errors = <String>[];
    final subscription = CeruRuntime.errors.listen(errors.add);
    addTearDown(subscription.cancel);

    final result = await const CeruRuntime().resolve(
      script: plugin,
      providerId: 'test',
      resource: {},
    );
    expect(result['ok'], false);
    expect(errors, ['音源请求过于频繁，请稍后重试']);
  });

  test('取消操作不会报告为插件错误', () async {
    final errors = <String>[];
    final subscription = CeruRuntime.errors.listen(errors.add);
    addTearDown(subscription.cancel);
    final token = CeruCancellationToken()..cancel();

    await expectLater(
      const CeruRuntime().resolve(
        script: plugin,
        providerId: 'test',
        resource: {},
        cancellationToken: token,
      ),
      throwsA(isA<CeruOperationCancelled>()),
    );
    expect(errors, isEmpty);
  });

  testWidgets('插件错误在应用顶部只显示一次', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RengarApp());
    await tester.runAsync(() async {
      try {
        await const CeruRuntime().search(
          script: plugin,
          providerId: 'test',
          query: 'a',
        );
      } on CeruPluginException {
        // The app listens for the error independently of the caller.
      }
    });
    await tester.pump();
    final toast = find.text('测试接口错误');
    expect(toast, findsOneWidget);
    expect(tester.getTopLeft(toast).dy, lessThan(100));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
