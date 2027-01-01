import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('真机加载 QuickJS 和 WASM，复用同一插件', (tester) async {
    addTearDown(PluginEngine.clearIdleState);
    const script = """
let n = 0;
export default {
  manifest: { apiVersion:1, id:'smoke', name:'Smoke', version:'1',
    providers:[{id:'tone',name:'Tone',capabilities:['search']}] },
  async search() {
    await new Promise(resolve => setTimeout(resolve, 10));
    const {instance} = await WebAssembly.instantiate(Uint8Array.fromBase64(
      'AGFzbQEAAAABBQFgAAF/AwIBAAcHAQNydW4AAAoGAQQAQSoL'));
    return {items:[{id:String(++n), title:String(instance.exports.run())}]};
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
      expect(result['items'].single['title'], '42');
    }
  });
}
