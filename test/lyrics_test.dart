import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:amlv/amlv.dart' show LyricLine;
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/lyrics_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_test.dart' show FakePlayer;

const plugin = '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"Test","provides":{"providers":[{"id":"test","name":"Test","protocols":["music.resolve@1","music.lyrics@1"]}]}};
exports.activate = async ctx => ctx.providers.register('test', {tracks:{
  lyrics: async (ref, operation) => {
    if (!operation.signal || ref.data.token !== 'original') throw new Error('bad arguments');
    return {format:'crlyric', lines:[{startTimeMs:1234, text:ref.id}]};
  }
}});
''';

class DelayedLyricsRuntime extends CeruRuntime {
  final requests = <String, Completer<Map<String, dynamic>>>{};
  @override
  Future<Map<String, dynamic>> lyrics({
    required String script,
    required String providerId,
    required Map<String, dynamic> resource,
  }) => requests.putIfAbsent(resource['id'] as String, Completer.new).future;
}

class LyricsPlayer extends FakePlayer {
  final positions = StreamController<Duration>.broadcast();
  Duration? sought;

  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Duration get position => Duration.zero;
  @override
  Future<void> seek(Duration? position, {int? index}) async {
    sought = position;
  }

  @override
  Future<void> dispose() async {
    await positions.close();
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('插件歌词调用保留资源引用和操作上下文', () async {
    final result = await const CeruRuntime().lyrics(
      script: plugin,
      providerId: 'test',
      resource: {
        'id': '42',
        'data': {'token': 'original'},
      },
    );
    expect(result['lines'][0]['text'], '42');
  });

  test('结构化歌词转换时保留时间偏移、翻译和逐字文本', () {
    final lines = parseCeruLyrics({
      'offsetMs': -500,
      'lines': [
        {
          'startTimeMs': 2000,
          'text': '第二句',
          'translations': [
            {'text': 'Second'},
          ],
        },
        {
          'words': [
            {'startTimeMs': 1000, 'text': '第'},
            {'startTimeMs': 1200, 'text': '一句'},
          ],
          'romanization': 'di yi ju',
        },
        {'startTimeMs': 500, 'text': ''},
      ],
    });
    expect(lines.map((line) => line.time.inMilliseconds), [500, 1500]);
    expect(lines.map((line) => line.content), ['第一句\ndi yi ju', '第二句\nSecond']);
  });

  testWidgets('歌词随播放进度高亮，点击歌词跳转到对应时间', (tester) async {
    final player = LyricsPlayer();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 300,
            child: LyricsView(
              player: player,
              lines: [
                LyricLine(time: const Duration(seconds: 1), content: '第一句'),
                LyricLine(time: const Duration(seconds: 3), content: '第二句'),
              ],
            ),
          ),
        ),
      ),
    );
    player.positions.add(const Duration(seconds: 1));
    await tester.pump();
    final first = tester.widget<Text>(find.text('第一句'));
    expect(
      first.style?.color,
      Theme.of(tester.element(find.text('第一句'))).colorScheme.onSurface,
    );
    await tester.tap(find.text('第二句'));
    expect(player.sought, const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
    unawaited(player.dispose());
  });

  test('切歌后旧歌词不会覆盖新歌曲，重播可复用缓存', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-lyrics-');
    await Directory('${dir.path}/sources').create();
    await File('${dir.path}/sources/fixture.js').writeAsString(plugin);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    final runtime = DelayedLyricsRuntime();
    final music = MusicController(player: FakePlayer(), runtime: runtime);
    await music.initialize();
    music.sources = [
      const MusicSource(
        id: 'fixture',
        name: 'Test',
        version: '1',
        author: '',
        pluginId: 'test.plugin',
      ),
    ];
    Song song(String id) => Song(
      id: id,
      title: id,
      artist: '',
      source: 'test',
      sourceId: 'fixture',
      url: 'https://example.com/$id.mp3',
      raw: {
        'ref': {'id': id},
      },
    );
    await music.play(song('1'));
    while (!runtime.requests.containsKey('1')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await music.play(song('2'));
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    runtime.requests['2']!.complete({
      'lines': [
        {'startTimeMs': 0, 'text': '新歌词'},
      ],
    });
    await Future<void>.delayed(Duration.zero);
    runtime.requests['1']!.complete({
      'lines': [
        {'startTimeMs': 0, 'text': '旧歌词'},
      ],
    });
    await Future<void>.delayed(Duration.zero);
    expect(music.lyrics.single.content, '新歌词');
    await music.loadLyrics();
    expect(music.lyrics.single.content, '新歌词');
    expect(runtime.requests.length, 2);
    music.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
  });
}
