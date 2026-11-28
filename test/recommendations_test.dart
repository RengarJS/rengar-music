import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/recommendations.dart';

const plugin = '''
exports.manifest = {id:'test.plugin', version:'1', config:{}, provides:{providers:[]}};
exports.activate = async ctx => {
  ctx.providers.register('fixture', {playlists:{
    categories: async operation => ({items:[{title:'精选',ref:{id:'featured',providerId:'fixture',kind:'playlist-category'}}]}),
    list: async (ref, cursor, operation) => ({items:[{title:ref.id,ref:{id:cursor || 'first',providerId:'fixture',kind:'playlist'},playlist:{artworkUrl:'https://example.com/a.jpg'}}],nextCursor:'next'}),
    get: async (ref, cursor, operation) => ({items:[{title:'歌曲',ref:{id:ref.id,providerId:'fixture',kind:'track'},metadata:{artists:['歌手']}}],nextCursor:cursor || 'more'})
  }, charts: {
    list: async operation => ({items:[{title:'热歌榜',ref:{id:'hot',providerId:'fixture',kind:'chart'}}]}),
    getTracks: async (ref, cursor, operation) => ({items:[{title:'榜单歌曲',ref:{id:ref.id,providerId:'fixture',kind:'track'},metadata:{artists:['歌手'],durationMs:123000}}],nextCursor:cursor})
  }});
};
''';

class FakeMusic extends MusicController {
  final requests = <(String, String)>[];
  Map<String, dynamic>? lastCategory;
  final chartRequests = <(String, String)>[];
  FakeMusic() {
    sources = [
      const MusicSource(
        id: 'source',
        name: '测试',
        version: '1',
        author: '测试',
        pluginId: 'test.plugin',
      ),
    ];
    selectedProvider = 'fixture';
    searchProviders = [
      const CeruProvider(
        id: 'fixture',
        name: '测试平台',
        protocols: ['music.search@1'],
      ),
    ];
    recommendationProviders = [
      const CeruProvider(
        id: 'fixture',
        name: '测试平台',
        protocols: ['music.list@1', 'music.playlist@1'],
      ),
    ];
  }
  @override
  Future<List<Map<String, dynamic>>> recommendationCategories(
    String providerId,
  ) async => [
    {
      'title': '精选',
      'ref': {
        'id': 'featured',
        'providerId': 'fixture',
        'scope': 'custom',
        'data': {'custom': 'preserved'},
      },
    },
  ];
  @override
  Future<(List<PlaylistEntry>, String?)> recommendationPlaylists(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) async {
    requests.add((providerId, '${ref['id']}'));
    lastCategory = ref;
    return (
      [
        PlaylistEntry.fromCeru({
          'title': cursor == '1' ? '第一张歌单' : '第二张歌单',
          'subtitle': providerId == 'mix' ? 'QQ音乐' : '',
          'ref': {'id': cursor ?? 'first', 'providerId': 'fixture'},
        }, 'source'),
      ],
      cursor == '1' ? 'next' : null,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> recommendationCharts(
    String providerId,
  ) async => [
    {
      'title': providerId == 'mix' ? 'QQ音乐 · 热歌榜' : '热歌榜',
      'ref': {'id': 'hot', 'providerId': 'fixture'},
    },
  ];
  @override
  Future<(List<Song>, String?)> recommendationChartSongs(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) async {
    chartRequests.add((providerId, '${ref['id']}'));
    return (
      [
        const Song(
          id: 'hot',
          title: '榜单歌曲',
          artist: '歌手',
          source: 'fixture',
          duration: Duration(seconds: 123),
        ),
      ],
      null,
    );
  }

  @override
  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    String? cursor,
  }) async => (
    [
      Song(
        id: '1',
        title: '歌单里的歌曲',
        artist: '歌手',
        source: 'fixture',
        sourceId: playlist.sourceId,
      ),
    ],
    null,
  );
}

class SlowMixMusic extends FakeMusic {
  final pending = Completer<(List<PlaylistEntry>, String?)>();

  @override
  Future<(List<PlaylistEntry>, String?)> recommendationPlaylists(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) => providerId == 'mix'
      ? pending.future
      : super.recommendationPlaylists(providerId, ref, cursor: cursor);
}

class MultipleChartsMusic extends FakeMusic {
  @override
  Future<List<Map<String, dynamic>>> recommendationCharts(
    String providerId,
  ) async => [
    {
      'title': '热歌榜',
      'ref': {'id': 'hot', 'providerId': providerId},
    },
    {
      'title': '新歌榜',
      'ref': {'id': 'new', 'providerId': providerId},
    },
  ];
}

class PagedChartMusic extends FakeMusic {
  final cursors = <String?>[];

  @override
  Future<(List<Song>, String?)> recommendationChartSongs(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) async {
    cursors.add(cursor);
    return (
      [
        Song(
          id: cursor ?? 'first',
          title: cursor == null ? '第一页榜单歌曲' : '第二页榜单歌曲',
          artist: '歌手',
          source: providerId,
        ),
      ],
      cursor == null ? 'page2' : null,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('歌单协议保留分类、资源引用和分页游标', () async {
    const runtime = CeruRuntime();
    final categories = await runtime.playlistCategories(
      script: plugin,
      providerId: 'fixture',
    );
    final category = Map<String, dynamic>.from(
      (categories['items'] as List).single['ref'],
    );
    final page = await runtime.playlistList(
      script: plugin,
      providerId: 'fixture',
      resource: category,
      cursor: 'next',
    );
    final entry = PlaylistEntry.fromCeru(
      Map<String, dynamic>.from((page['items'] as List).single),
      'source',
    );
    expect(entry.title, 'featured');
    expect(entry.ref['id'], 'next');
    expect(entry.artwork, 'https://example.com/a.jpg');
    expect(page['nextCursor'], 'next');
    final detail = await runtime.playlistGet(
      script: plugin,
      providerId: 'fixture',
      resource: entry.ref,
      cursor: 'page2',
    );
    final song = Song.fromCeru(
      Map<String, dynamic>.from((detail['items'] as List).single),
      sourceId: entry.sourceId,
    );
    expect(song.id, 'next');
    expect(song.source, 'fixture');
    expect(song.sourceId, 'source');
    expect(detail['nextCursor'], 'page2');
    final charts = await runtime.chartList(
      script: plugin,
      providerId: 'fixture',
    );
    final chartRef = Map<String, dynamic>.from(
      (charts['items'] as List).single['ref'],
    );
    final tracks = await runtime.chartTracks(
      script: plugin,
      providerId: 'fixture',
      resource: chartRef,
      cursor: 'more',
    );
    final chartSong = Song.fromCeru(
      Map<String, dynamic>.from((tracks['items'] as List).single),
    );
    expect(chartSong.id, 'hot');
    expect(chartSong.duration, const Duration(seconds: 123));
    expect(tracks['nextCursor'], 'more');
  });

  test('实际插件使用模拟 QQ 榜单响应返回热歌榜引用', () async {
    final file = File('cr3-music-source.js');
    if (!await file.exists()) return;
    const runtime = CeruRuntime(
      testResponse: {
        'status': 200,
        'headers': <String, String>{},
        'body': '{"code":0,"data":{"topList":[{"id":26,"topTitle":"热歌榜","picUrl":"https://example.com/chart.jpg","listenCount":100}]}}',
      },
    );
    final result = await runtime.chartList(
      script: await file.readAsString(),
      providerId: 'tx',
    );
    final chart = (result['items'] as List).single as Map;
    expect(chart['title'], '热歌榜');
    expect((chart['ref'] as Map)['id'], '26');
    expect((chart['ref'] as Map)['providerId'], 'tx');
  });

  test('实际插件的聚合分类包含各平台', () async {
    final file = File('cr3-music-source.js');
    if (!await file.exists()) return;
    final result = await const CeruRuntime().playlistCategories(
      script: await file.readAsString(),
      providerId: 'mix',
    );
    final items = (result['items'] as List).cast<Map>();
    expect(items.map((item) => (item['ref'] as Map)['id']), contains('tx'));
    expect(items.map((item) => (item['ref'] as Map)['id']), contains('wy'));
  });

  testWidgets('推荐跟随搜索平台，聚合保留平台分类和来源', (tester) async {
    final music = FakeMusic();
    addTearDown(music.dispose);
    const mix = CeruProvider(
      id: 'mix',
      name: '聚合',
      protocols: ['music.search@1', 'music.list@1', 'music.playlist@1'],
    );
    const wy = CeruProvider(
      id: 'wy',
      name: '网易云音乐',
      protocols: ['music.search@1', 'music.list@1', 'music.playlist@1'],
    );
    music.searchProviders = [mix, wy];
    music.recommendationProviders = [mix, wy];
    music.selectedProvider = 'mix';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Recommendations(music: music, openSources: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('切换推荐平台'), findsNothing);
    expect(music.requests.last, ('mix', '全部'));
    expect(find.text('QQ音乐'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'QQ音乐 · 热歌榜'), findsOneWidget);
    expect(music.chartRequests, [('mix', 'hot')]);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'QQ音乐 · 热歌榜'))
          .selected,
      isTrue,
    );
    await tester.tap(find.text('精选').last);
    await tester.pumpAndSettle();
    expect(music.requests.last, ('mix', 'featured'));
    expect(music.lastCategory!['scope'], 'custom');
    expect((music.lastCategory!['data'] as Map)['custom'], 'preserved');
    music.selectProvider('wy');
    await tester.pumpAndSettle();
    expect(music.requests.last, ('wy', '全部'));
    expect(find.text('QQ音乐 · 热歌榜'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '热歌榜'), findsOneWidget);
    expect(music.chartRequests, [('mix', 'hot'), ('wy', 'hot')]);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '热歌榜'))
          .selected,
      isTrue,
    );
  });

  testWidgets('普通平台默认加载首个榜单，仍可切换其他榜单', (tester) async {
    final music = MultipleChartsMusic();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Recommendations(music: music, openSources: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(music.chartRequests, [('fixture', 'hot')]);
    await tester.scrollUntilVisible(
      find.text('榜单歌曲'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('榜单歌曲'), findsOneWidget);
    final first = find.widgetWithText(ChoiceChip, '热歌榜');
    expect(tester.widget<ChoiceChip>(first).selected, isTrue);

    final second = find.widgetWithText(ChoiceChip, '新歌榜');
    await tester.ensureVisible(second);
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(music.chartRequests, [('fixture', 'hot'), ('fixture', 'new')]);
    expect(tester.widget<ChoiceChip>(second).selected, isTrue);
  });

  testWidgets('聚合榜单自动加载第一项的歌曲', (tester) async {
    final music = FakeMusic();
    addTearDown(music.dispose);
    const mix = CeruProvider(
      id: 'mix',
      name: '聚合',
      protocols: ['music.search@1', 'music.list@1', 'music.playlist@1'],
    );
    music.searchProviders = [mix];
    music.recommendationProviders = [mix];
    music.selectedProvider = 'mix';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Recommendations(music: music, openSources: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('榜单歌曲'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('榜单歌曲'), findsOneWidget);
    expect(music.chartRequests, [('mix', 'hot')]);
  });

  testWidgets('切换平台后旧聚合请求不会覆盖新内容', (tester) async {
    final music = SlowMixMusic();
    addTearDown(music.dispose);
    const mix = CeruProvider(
      id: 'mix',
      name: '聚合',
      protocols: ['music.search@1'],
    );
    const wy = CeruProvider(
      id: 'wy',
      name: '网易云音乐',
      protocols: ['music.search@1'],
    );
    music.searchProviders = [mix, wy];
    music.recommendationProviders = [mix, wy];
    music.selectedProvider = 'mix';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Recommendations(music: music, openSources: () {}),
        ),
      ),
    );
    await tester.pump();
    music.selectProvider('wy');
    await tester.pumpAndSettle();
    music.pending.complete((
      [
        PlaylistEntry.fromCeru({
          'title': '过期歌单',
          'ref': {'id': 'old', 'providerId': 'tx'},
        }, 'source'),
      ],
      null,
    ));
    await tester.pumpAndSettle();
    expect(find.text('过期歌单'), findsNothing);
    expect(find.text('第一张歌单'), findsOneWidget);
  });

  testWidgets('选择平台后浏览歌单、分页并打开详情', (tester) async {
    final music = FakeMusic();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Recommendations(
            music: music,
            searchBar: const SizedBox.shrink(),
            openSources: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一张歌单'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('榜单歌曲'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('榜单歌曲'), findsOneWidget);
    expect(find.text('2:03'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('加载更多'),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('第二张歌单'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('第一张歌单'),
      -200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('第一张歌单'));
    await tester.pumpAndSettle();
    expect(find.text('歌单里的歌曲'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
  });
  testWidgets('榜单支持加载后续歌曲', (tester) async {
    final music = PagedChartMusic();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Recommendations(music: music, openSources: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('加载更多榜单歌曲'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('加载更多榜单歌曲'));
    await tester.pumpAndSettle();
    expect(music.cursors, [null, 'page2']);
    expect(find.text('第一页榜单歌曲'), findsOneWidget);
    expect(find.text('第二页榜单歌曲'), findsOneWidget);
    expect(find.text('加载更多榜单歌曲'), findsNothing);
  });

  testWidgets('小屏大字下歌单和榜单可浏览', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = FakeMusic();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 700),
            textScaler: TextScaler.linear(1.4),
          ),
          child: Scaffold(
            body: Recommendations(music: music, openSources: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一张歌单'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('榜单歌曲'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('榜单歌曲'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
