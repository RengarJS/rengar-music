import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rengar_music/core/plugin_runtime.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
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
  });
}
