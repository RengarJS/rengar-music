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
            {'startTimeMs': 1200, 'durationMs': 400, 'text': '一句'},
          ],
          'romanization': 'di yi ju',
        },
        {'startTimeMs': 500, 'text': ''},
      ],
    });
    expect(lines.map((line) => line.time.inMilliseconds), [500, 1500]);
    expect(lines.map((line) => line.content), ['第一句\ndi yi ju', '第二句\nSecond']);
    expect(lines.first, isA<TimedLyricLine>());
    expect(
      (lines.first as TimedLyricLine).words.map(
        (word) => word.time.inMilliseconds,
      ),
      [500, 700],
    );
    expect(
      (lines.first as TimedLyricLine).words.last.endTime,
      const Duration(milliseconds: 1100),
    );
  });

  test('逐字数据不完整或与歌词不一致时回退为整行歌词', () {
    final lines = parseCeruLyrics({
      'lines': [
        {
          'startTimeMs': 0,
          'text': '你好',
          'words': [
            {'text': '你', 'startTimeMs': 0},
            {'text': '好'},
          ],
        },
        {
          'startTimeMs': 1000,
          'text': '你好！',
          'words': [
            {'text': '你好', 'startTimeMs': 1000},
          ],
        },
      ],
    });
    expect(lines, hasLength(2));
    expect(lines.every((line) => line is! TimedLyricLine), isTrue);
  });

  testWidgets('逐字歌词随进度和回退更新颜色', (tester) async {
    final player = LyricsPlayer();
    final lines = parseCeruLyrics({
      'lines': [
        {
          'startTimeMs': 1000,
          'text': '你好',
          'translations': [
            {'text': 'Hello'},
          ],
          'words': [
            {'text': '你', 'startTimeMs': 1000},
            {'text': '好', 'startTimeMs': 2000, 'endTimeMs': 3000},
          ],
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 300,
            child: LyricsView(player: player, lines: lines),
          ),
        ),
      ),
    );
    final clip = find.byKey(const ValueKey('lyric_highlight_clip'));
    double filledWidth() {
      final widget = tester.widget<ClipPath>(clip);
      return widget.clipper!.getClip(tester.getSize(clip)).getBounds().width;
    }

    player.positions.add(const Duration(milliseconds: 1500));
    await tester.pump();
    await tester.pump();
    final halfFirst = filledWidth();
    player.positions.add(const Duration(milliseconds: 2000));
    await tester.pump();
    await tester.pump();
    final fullFirst = filledWidth();
    expect(halfFirst, greaterThan(0));
    expect(halfFirst, closeTo(fullFirst / 2, 0.1));
    player.positions.add(const Duration(milliseconds: 2500));
    await tester.pump();
    await tester.pump();
    expect(filledWidth(), greaterThan(fullFirst));
    player.positions.add(const Duration(milliseconds: 1500));
    await tester.pump();
    await tester.pump();
    expect(filledWidth(), closeTo(halfFirst, 0.1));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPreview(player: player, lines: lines),
        ),
      ),
    );
    player.positions.add(const Duration(milliseconds: 1500));
    await tester.pump();
    await tester.pump();
    expect(filledWidth(), greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    unawaited(player.dispose());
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
    await tester.pumpAndSettle();
    final first = tester.widget<Text>(find.text('第一句'));
    expect(
      first.style?.color,
      Theme.of(tester.element(find.text('第一句'))).colorScheme.primary,
    );
    expect(
      tester.widget<Text>(find.text('第二句')).style?.color,
      Theme.of(tester.element(find.text('第二句'))).colorScheme.onSurfaceVariant
          .withValues(alpha: .55),
    );
    await tester.tap(find.text('第二句'));
    expect(player.sought, const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
    unawaited(player.dispose());
  });

  testWidgets('歌词偏移立即影响预览、高亮和点击跳转', (tester) async {
    final player = LyricsPlayer();
    final lines = [
      LyricLine(time: Duration.zero, content: '第一句'),
      LyricLine(time: const Duration(seconds: 1), content: '第二句'),
    ];

    Widget view(Duration offset, {bool preview = false}) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 300,
          child: preview
              ? LyricsPreview(player: player, lines: lines, offset: offset)
              : LyricsView(player: player, lines: lines, offset: offset),
        ),
      ),
    );

    Color? color(String text) =>
        tester.widget<Text>(find.text(text)).style?.color;
    await tester.pumpWidget(view(Duration.zero));
    player.positions.add(const Duration(milliseconds: 900));
    await tester.pump();
    final primary = Theme.of(tester.element(find.text('第一句')))
        .colorScheme
        .primary;
    expect(color('第一句'), primary);
    await tester.pumpWidget(view(const Duration(milliseconds: 100)));
    expect(color('第二句'), primary);
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二句'));
    expect(player.sought, const Duration(milliseconds: 900));
    await tester.tap(find.text('第一句'));
    expect(player.sought, Duration.zero);
    await tester.pumpWidget(view(const Duration(milliseconds: -100)));
    expect(color('第一句'), primary);
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二句'));
    expect(player.sought, const Duration(milliseconds: 1100));

    await tester.pumpWidget(view(Duration.zero, preview: true));
    player.positions.add(const Duration(milliseconds: 900));
    await tester.pump();
    expect(find.text('第一句'), findsOneWidget);
    await tester.pumpWidget(
      view(const Duration(milliseconds: 100), preview: true),
    );
    expect(find.text('第一句'), findsNothing);
    expect(find.text('第二句'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    unawaited(player.dispose());
  });

  testWidgets('歌词自动滚动时保留当前行之前的两句', (tester) async {
    final player = LyricsPlayer();
    final lines = List.generate(
      20,
      (index) => LyricLine(
        time: Duration(seconds: index),
        content: '歌词 $index',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            key: const ValueKey('lyrics_viewport'),
            height: 300,
            child: LyricsView(player: player, lines: lines),
          ),
        ),
      ),
    );
    player.positions.add(const Duration(seconds: 10));
    await tester.pump();
    await tester.pumpAndSettle();

    final top = tester
        .getTopLeft(find.byKey(const ValueKey('lyrics_viewport')))
        .dy;
    expect(tester.getTopLeft(find.text('歌词 8')).dy, closeTo(top, 1));
    expect(tester.getTopLeft(find.text('歌词 9')).dy, greaterThan(top));
    expect(tester.getTopLeft(find.text('歌词 10')).dy, greaterThan(top));
    expect(
      tester.widget<Text>(find.text('歌词 10')).style?.color,
      Theme.of(tester.element(find.text('歌词 10'))).colorScheme.primary,
    );

    player.positions.add(const Duration(seconds: 19));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('歌词 17')).dy, closeTo(top, 1));
    expect(tester.getBottomLeft(find.text('歌词 19')).dy, lessThan(top + 150));

    await tester.drag(find.byType(LyricsView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('歌词 19')).dy, lessThan(top + 150));

    player.positions.add(const Duration(seconds: 1));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('歌词 0')).dy, greaterThanOrEqualTo(top));
    await tester.pumpWidget(const SizedBox());
    unawaited(player.dispose());
  });

  testWidgets('歌词预览的当前行跟随深浅主题色', (tester) async {
    final player = LyricsPlayer();
    final lines = [
      LyricLine(time: Duration.zero, content: '当前歌词'),
      LyricLine(time: const Duration(seconds: 3), content: '下一句'),
    ];
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final scheme = ColorScheme.fromSeed(
        seedColor: Colors.deepPurple,
        brightness: brightness,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: scheme),
          home: Scaffold(
            body: LyricsPreview(player: player, lines: lines),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('当前歌词')).style?.color,
        scheme.primary,
      );
      expect(
        tester.widget<Text>(find.text('下一句')).style?.color,
        scheme.onSurfaceVariant.withValues(alpha: .55),
      );
    }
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
    final newLyricsReady = Completer<void>();
    void onLyricsChanged() {
      if (music.lyrics.isNotEmpty &&
          music.lyrics.first.content == '新歌词' &&
          !newLyricsReady.isCompleted) {
        newLyricsReady.complete();
      }
    }

    music.addListener(onLyricsChanged);
    runtime.requests['2']!.complete({
      'lines': [
        {'startTimeMs': 0, 'text': '新歌词'},
      ],
    });
    await newLyricsReady.future.timeout(const Duration(seconds: 5));
    music.removeListener(onLyricsChanged);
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
    runtime.requests.remove('2');
    final failedRefresh = music.loadLyrics(forceRefresh: true);
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    runtime.requests['2']!.completeError(StateError('lyrics unavailable'));
    await failedRefresh;
    expect(music.lyricsError, '获取歌词失败，请重试');
    runtime.requests.remove('2');
    final retry = music.loadLyrics(forceRefresh: true);
    while (!runtime.requests.containsKey('2')) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    runtime.requests['2']!.complete({
      'lines': [
        {'startTimeMs': 0, 'text': '重新拉取的歌词'},
      ],
    });
    await retry;
    expect(music.lyrics.single.content, '重新拉取的歌词');
    await music.loadLyrics();
    expect(music.lyrics.single.content, '重新拉取的歌词');
    music.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await dir.delete(recursive: true);
  });
}
