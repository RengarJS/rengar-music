import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_webview.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('WebView Worker 可以导入适配器模块', (tester) async {
    final manifest = await PluginEngine.inspect('''
export default {
  manifest: { apiVersion: 1, kind: 'adapter', id: 'example.adapter',
    name: '测试适配器 #1 100%', version: '1.0.0' },
  adapt(source) { return source; }
};
''');
    expect(manifest.isAdapter, isTrue);
    expect(manifest.name, '测试适配器 #1 100%');
  });

  testWidgets('WebView Worker 支持 WASM 并阻止直接联网', (tester) async {
    final result = await const PluginRuntime().search(
      script: """
export default {
  manifest: { apiVersion:1, id:'browser', name:'Browser', version:'1',
    providers:[{id:'tone',name:'Tone',capabilities:['search']}] },
  async search() {
    await WebAssembly.instantiate(new Uint8Array([0,97,115,109,1,0,0,0]));
    const blocked = await fetch('data:text/plain,hello').then(()=>false,()=>true);
    return {items:[{id:'1', title:blocked ? 'blocked' : 'open'}]};
  }
}
""",
      providerId: 'tone',
      query: 'a',
    );
    expect(result['items'].single['title'], 'blocked');
    expect(PluginWebView.defaultHost.hasBridge, isTrue);
  });

  testWidgets('WebView 复用宿主与流式音频 Worker', (tester) async {
    const runtime = PluginRuntime();
    const script = '''
let calls = 0;
export default {
  manifest: { apiVersion: 1, id: 'stream', name: 'Stream', version: '1',
    providers: [{ id: 'tone', name: 'Tone', capabilities: ['audio.transform'] }] },
  transformAudio(ctx, { offset, data }) {
    calls++;
    const raw = Uint8Array.from(atob(data), c => c.charCodeAt(0));
    raw[0] = (raw[0] ^ (offset & 255)) & 255;
    raw[1] = calls & 255;
    let bin = '';
    const step = 0x8000;
    for (let i = 0; i < raw.length; i += step) {
      bin += String.fromCharCode(...raw.subarray(i, i + step));
    }
    return { data: btoa(bin) };
  }
}
''';
    final transformer = runtime.openAudioTransform(
      script: script,
      providerId: 'tone',
      info: const {},
    );
    addTearDown(transformer.close);
    final token = PluginCancellationToken();
    final chunk = List<int>.filled(256 * 1024, 0x2a);
    for (var i = 0; i < 20; i++) {
      final out = await transformer.transform(i * chunk.length, chunk, token);
      expect(out.length, chunk.length);
      expect(out[0], 0x2a ^ ((i * chunk.length) & 255));
      expect(out[1], i + 1);
    }
    expect(PluginWebView.defaultHost.hasBridge, isTrue);
  });
}
