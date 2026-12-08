import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '通过隔离运行时加载兼容层并调用插件搜索',
    (tester) async {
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
    },
    skip: binding is! IntegrationTestWidgetsFlutterBinding,
  );
}
