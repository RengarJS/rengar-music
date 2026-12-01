import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_manifest.dart';

void main() {
  const plugin = '''exports.manifest = {
    "manifestVersion": 3,
    "id": "local.demo",
    "name": "有大括号 } 的插件",
    "version": "1.2.3",
    "author": "测试",
    "engines": {"logicRuntime": "ceru-js@1"},
    "config": {"apiKey": "private-value"},
    "provides": {"providers": [
      {"id":"tx", "name":"QQ音乐", "protocols":["music.search@1", "music.resolve@1"], "qualities":["128k", "flac", "128k", null]}
    ], "actions": [{"id":"search"}]}
  }; exports.activate = function() {};''';

  test('识别澜音清单及其能力，不暴露私有配置', () {
    final manifest = CeruManifest.parse(plugin);
    expect(manifest.name, '有大括号 } 的插件');
    expect(manifest.providers.single.canSearch, isTrue);
    expect(manifest.providers.single.canResolve, isTrue);
    expect(manifest.providers.single.qualities, ['128k', 'flac']);
    expect(manifest.actions, ['search']);
  });

  test('拒绝旧格式和不支持的协议', () {
    expect(
      () => CeruManifest.parse('const lx = globalThis.lx'),
      throwsFormatException,
    );
    expect(
      () => CeruManifest.parse(plugin.replaceFirst('ceru-js@1', 'ceru-js@2')),
      throwsFormatException,
    );
  });
}
