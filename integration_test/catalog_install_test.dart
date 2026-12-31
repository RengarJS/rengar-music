import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_engine.dart';

// Run against a local backend. This only downloads and inspects the plugin,
// without requesting any music platform resources.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const base = String.fromEnvironment(
    'CATALOG_TEST_URL',
    defaultValue: 'http://127.0.0.1:3000',
  );
  testWidgets('下载并在 WebView 中校验实际发布的 JS，重启复用缓存', (tester) async {
    final directory = await Directory.systemTemp.createTemp('catalog-install-');
    addTearDown(() => directory.delete(recursive: true));
    final store = CatalogStore(
      api: const ApiClient(baseUrl: base),
      directory: () async => directory,
    );
    final installed = await store.update(null);
    final cached = await store.read();
    expect(installed, isNotNull);
    expect(cached!.script, installed!.script);
    final manifest = await PluginEngine.inspect(cached.script);
    expect(manifest.id, CatalogPlugin.id);
    expect(manifest.version, cached.source.version);
    expect(
      manifest.providers.map((p) => p.id).toSet(),
      CatalogPlugin.platforms,
    );
    expect(manifest.providers.any((p) => p.canResolve), isFalse);
    expect(await store.update(cached), isNull);
  });
}
