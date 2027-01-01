import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_worker.dart';

// Optional local regression check. Never bundle or print the user's source.
// Pass --dart-define=CERU_SOURCE=<path to the original Ceru V3 JS file>.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const path = String.fromEnvironment('CERU_SOURCE');
  if (path.isEmpty) {
    test('Ceru 本地原包检查', () {}, skip: '未提供 CERU_SOURCE');
    return;
  }
  test('原生库可以分别实例化 Ceru 9.1.7 内嵌的两个 WASM 模块', () async {
    final source = await File(path).readAsString();
    final modules = RegExp(r'AGFzbQ[A-Za-z0-9+/=]+').allMatches(source);
    expect(modules.length, 2);
    for (final module in modules) {
      final worker = PluginWorker();
      try {
        final result = await worker.open("export default '${module[0]}';", r"""
import data from 'plugin';
const mod = await WebAssembly.compile(Uint8Array.fromBase64(data));
const imports = Object.create(null);
for (const item of WebAssembly.Module.imports(mod)) {
  if (item.kind !== 'function') throw Error();
  const group = imports[item.module] ??= Object.create(null);
  group[item.name] = () => { throw Error('Unexpected host call'); };
}
const instance = new WebAssembly.Instance(mod, imports);
postMessage(JSON.stringify({exports: Object.keys(instance.exports).length}));
""");
        expect(result['exports'], greaterThan(0));
      } finally {
        await worker.close();
      }
    }
  });
  for (final name in ['ceru-v3-adapter', 'cr3-playback-adapter']) {
    test('QuickJS 离线加载 $name 并解析模拟响应', () async {
      final adapter = await File('../plugins/$name.js').readAsString();
      final source = await File(path).readAsString();
      final script = PluginEngine.bind(adapter, source);
      final manifest = await PluginEngine.inspect(script);
      expect(manifest.providers.map((p) => p.id), contains('tx'));
      final worker = PluginWorker();
      addTearDown(worker.close);
      final result = await worker.open(script, r"""
import entry from 'plugin';
const plugin = entry.adapt(globalThis.__rengarSource);
let requests = 0;
const url = 'https://example.invalid/offline.mp3';
const response = await plugin.resolve({
  async request() {
    requests++;
    return {status:200, headers:{}, body:JSON.stringify({code:200, data:{url}})};
  }
}, {provider:'tx',id:'1',quality:'128k'});
postMessage(JSON.stringify({requests, resolved:response.url === url}));
""");
      expect(result['requests'], greaterThan(0));
      expect(result['resolved'], isTrue);
    });
  }
}
