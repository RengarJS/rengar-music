import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_worker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(PluginEngine.clearIdleState);

  test('取消等待中的任务后新会话可正常执行', () async {
    final worker = PluginWorker();
    addTearDown(worker.close);
    final cancel = Completer<void>();
    await worker.open('export default 1;', '''
globalThis.onmessage = () => setTimeout(() => postMessage('{}'), 30000);
postMessage('{}');
''');
    final pending = worker.send({}, cancelled: cancel.future);
    cancel.complete();
    await expectLater(pending, throwsFormatException);
    expect(worker.isAlive, isFalse);
  });

  test('拒绝文件模块和同步死循环', () async {
    await expectLater(
      PluginEngine.inspect("import 'qjs:std';"),
      throwsFormatException,
    );
    await expectLater(
      PluginEngine.inspect('while(true){} export default {};'),
      throwsFormatException,
    );
  });

  test('定时器、文本编解码和随机器可用，调用完成后可复用', () async {
    const script = """
let n = 0;
export default {
  manifest: {apiVersion:1,id:'reuse',name:'Reuse',version:'1',
    providers:[{id:'tone',name:'Tone',capabilities:['search']}]},
  async search() {
    await new Promise(resolve => setTimeout(resolve, 5));
    crypto.getRandomValues(new Uint32Array(8));
    const title = new TextDecoder().decode(new TextEncoder().encode('测试'));
    return {items:[{id:String(++n),title}]};
  }
};
""";
    for (var i = 1; i <= 2; i++) {
      final result = await const PluginRuntime().search(
        script: script,
        providerId: 'tone',
        query: 'test',
      );
      expect(result['items'].single['id'], '$i');
      expect(result['items'].single['title'], '测试');
    }
  });
  test('QuickJS Worker 可以导入适配器模块', () async {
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

  test('QuickJS Worker 支持 WASM 并阻止直接联网', () async {
    final result = await const PluginRuntime().search(
      script: """
export default {
  manifest: { apiVersion:1, id:'browser', name:'Browser', version:'1',
    providers:[{id:'tone',name:'Tone',capabilities:['search']}] },
  async search() {
    const {instance} = await WebAssembly.instantiate(Uint8Array.fromBase64(
      'AGFzbQEAAAABBQFgAAF/AwIBAAcHAQNydW4AAAoGAQQAQSoL'));
    if (instance.exports.run() !== 42) throw Error();
    const blocked = await fetch('data:text/plain,hello').then(()=>false,()=>true);
    return {items:[{id:'1', title:blocked ? 'blocked' : 'open'}]};
  }
}
""",
      providerId: 'tone',
      query: 'a',
    );
    expect(result['items'].single['title'], 'blocked');
  });

  test('QuickJS 复用宿主与流式音频 Worker', () async {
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
  });
}
