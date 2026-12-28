import 'plugin_browser.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

void main() {
  useBrowserPlugins();
  TestWidgetsFlutterBinding.ensureInitialized();

  test('只启用可用平台并保护聚合入口和必要依赖', () async {
    final dir = await Directory.systemTemp.createTemp('partial_platform_');
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final music = MusicController(player: _Player());
    addTearDown(music.dispose);

    Future<void> load(String script) async => music.importSource(
      fileBytes: utf8.encode(script),
      confirm: (_, _) async => true,
    );

    await load('''
export default {manifest:{apiVersion:1,id:'rengar.official.data',name:'Data',version:'1',
 providers:[{id:'tone',name:'Tone',capabilities:['search']},
 {id:'ghost',name:'Ghost',capabilities:['search']}],
 aggregate:{capabilities:['search']}},search(){return {items:[]}}}
''');
    await load('''
export default {manifest:{apiVersion:1,id:'mixed',name:'Mixed',version:'1',
 providers:[{id:'tone',name:'Tone',capabilities:['music.resolve']},
 {id:'own',name:'Own',capabilities:['music.resolve','search']},
 {id:'ghost',name:'Ghost',capabilities:['search']},
 {id:'ap',name:'Apple Music',capabilities:['music.resolve']}],
 aggregate:{capabilities:['search']}},search(){return {items:[]}},resolve(){}}
''');
    expect(music.selectedSource?.pluginId, 'mixed');
    expect(music.searchProviders.map((p) => p.id), ['tone', 'own']);
    await music.enableSource(music.sources.first, false);
    expect(music.searchProviders.map((p) => p.id), ['own']);
    await music.enableSource(music.sources.first, true);
    expect(music.searchProviders.map((p) => p.id), ['tone', 'own']);

    await load('''
export default {manifest:{apiVersion:1,id:'dependent',name:'Dependent',version:'1',
 providers:[{id:'tone',name:'Tone',capabilities:['music.resolve']}]},resolve(){}}
''');
    await expectLater(
      music.enableSource(music.sources.first, false),
      throwsFormatException,
    );
    await expectLater(
      music.removeSource(music.sources.first),
      throwsFormatException,
    );
    await load('''
export default {manifest:{apiVersion:1,id:'unsupported',name:'Unsupported',version:'1',
 providers:[{id:'ap',name:'Apple Music',capabilities:['music.resolve']}]},resolve(){}}
''');
    final unsupported = music.sources.singleWhere(
      (s) => s.pluginId == 'unsupported',
    );
    expect(music.activationError(unsupported), contains('支持同平台'));
    await expectLater(
      music.enableSource(unsupported, true),
      throwsFormatException,
    );
  });
}
