import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music.dart';
import 'package:integration_test/integration_test.dart';

import 'audio_stream_playback_test.dart' as audio_stream_playback_test;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  audio_stream_playback_test.main();
  testWidgets('导入、搜索、更新和移除 JS 插件', (tester) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final url = 'http://127.0.0.1:${server.port}/plugin.js';
    var version = '1.0.0';
    server.listen((request) async {
      request.response.write('''
export default {
  manifest: {
    apiVersion: 1, id: 'test.lifecycle', name: 'Example',
    version: '$version', updateUrl: '$url',
    providers: [{ id: 'tone', name: 'Tone', capabilities: ['search'] }]
  },
  search(ctx, {query}) {
    return {items: [{id:'song', title: query + ' $version'}]}
  }
}
''');
      await request.response.close();
    });
    final music = MusicController();
    try {
      await music.importSource(url: url, confirm: (_, _) async => true);
      expect(music.selectedProvider, 'tone');
      await music.search('歌曲');
      expect(music.results.single.title, '歌曲 1.0.0');
      version = '1.0.1';
      await music.updateSource(
        music.selectedSource!,
        confirm: (_) async => true,
      );
      await music.search('歌曲');
      expect(music.results.single.title, '歌曲 1.0.1');
    } finally {
      for (final source in music.sources.toList()) {
        await music.removeSource(source);
      }
      music.dispose();
      await server.close(force: true);
    }
  });
}
