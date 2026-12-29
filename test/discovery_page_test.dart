import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/song_item.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

Map<String, dynamic> group(
  String id,
  String title,
  List<Map<String, dynamic>> children,
) => {'id': id, 'title': title, 'children': children};
Map<String, dynamic> item(
  String kind,
  String id,
  String title, [
  String provider = 'tone',
]) => {'kind': kind, 'id': id, 'title': title, 'provider': provider};

class _Music extends MusicController {
  _Music() : super(player: _Player()) {
    sources = [
      const MusicSource(
        id: 'demo',
        name: '测试音源',
        version: '1',
        author: '',
        pluginId: 'demo',
        aggregate: PluginProvider(
          id: 'aggregate',
          name: '聚合',
          capabilities: ['discover'],
        ),
        platforms: [
          PluginProvider(id: 'tone', name: '测试平台', capabilities: ['discover']),
        ],
      ),
    ];
    recommendationProviders = [
      sources.first.aggregate!,
      ...sources.first.platforms,
    ];
    selectedProvider = 'aggregate';
  }
  PluginCancellationToken? discoveryToken;
  final requests = <String>[];
  final ranks = <(String, String?)>[];
  Song? played;
  bool fail = false, failNextRank = false;
  @override
  Future<List<Map<String, dynamic>>> discover(
    String providerId, {
    PluginCancellationToken? cancellationToken,
  }) async {
    discoveryToken = cancellationToken;
    requests.add(providerId);
    final lists = [
      group('hot', '热门', [item('playlist', 'a', '热门歌单A')]),
      group(
        providerId == 'aggregate' ? 'platform-tone' : 'rock',
        providerId == 'aggregate' ? '测试平台' : '摇滚',
        [item('playlist', 'b', '分类歌单B')],
      ),
    ];
    final charts = [
      item('rank', 'first', '流行指数榜'),
      item('rank', 'second', '热歌榜'),
    ];
    return [
      group('recommend', '热门歌单', lists),
      group(
        'charts',
        '热门榜单',
        providerId == 'aggregate'
            ? [
                group('hot', '热门', charts),
                group('platform-tone', '测试平台', [charts[1]]),
              ]
            : charts,
      ),
    ];
  }

  @override
  Future<(List<Song>, String?)> rankSongs(
    PlaylistEntry rank, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
  }) async {
    ranks.add((rank.id, cursor));
    if (fail || (failNextRank && cursor != null)) throw Exception('不可用');
    return (
      [
        Song(
          id: '${rank.id}$cursor',
          title: '${rank.title}${cursor == null ? '第一首' : '第二首'}',
          artist: '歌手',
          source: rank.provider,
        ),
      ],
      cursor == null ? 'next' : null,
    );
  }

  @override
  int addToQueue(
    Song song, {
    bool next = false,
    PlaylistEntry? playlist,
    String? localPlaylistId,
  }) {
    played = song;
    return 0;
  }

  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {}
}

class _PagedMusic extends _Music {
  _PagedMusic() {
    const aggregate = PluginProvider(
      id: 'aggregate',
      name: '聚合',
      capabilities: ['discover', 'playlist.list'],
    );
    const platform = PluginProvider(
      id: 'tone',
      name: '测试平台',
      capabilities: ['discover', 'playlist.list', 'playlist.detail'],
    );
    sources = [
      const MusicSource(
        id: 'demo',
        name: '测试',
        version: '1',
        author: '',
        pluginId: 'demo',
        aggregate: aggregate,
        platforms: [platform],
      ),
    ];
    recommendationProviders = [aggregate, platform];
  }
  final pages = <(String, String, String?)>[];
  bool failPage = false;
  @override
  Future<(List<Map<String, dynamic>>, String?)> discoveryPlaylists(
    String sourceId,
    String providerId,
    String category, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
  }) async {
    pages.add((providerId, category, cursor));
    if (cursor != null && failPage) throw Exception('offline');
    return (
      cursor == null
          ? [item('playlist', 'page1', '第一页歌单')]
          : [
              item('playlist', 'page1', '第一页歌单'),
              item('playlist', 'page2', '第二页歌单'),
            ],
      cursor == null ? 'next' : null,
    );
  }
}

class _SameNamedRanksMusic extends _Music {
  @override
  Future<List<Map<String, dynamic>>> discover(
    String providerId, {
    PluginCancellationToken? cancellationToken,
  }) async => [
    group('charts', '插件排行', [
      item('rank', 'qq', '飙升榜', 'tx'),
      item('rank', 'netease', '飙升榜', 'wy'),
    ]),
  ];
}

void main() {
  testWidgets('同名榜单在横栏和展开菜单中显示所属平台图标', (tester) async {
    final music = _SameNamedRanksMusic();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Recommendations(music: music)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('插件排行'), findsOneWidget);
    expect(find.text('这里暂时没有歌单'), findsNothing);
    final icons = find.descendant(
      of: find.widgetWithText(InkWell, '飙升榜'),
      matching: find.byType(PlatformIcon),
    );
    expect(tester.widgetList<PlatformIcon>(icons).map((icon) => icon.id), [
      'tx',
      'wy',
    ]);
    await tester.tap(find.byTooltip('更多榜单'));
    await tester.pumpAndSettle();
    expect(tester.widgetList<PlatformIcon>(icons).map((icon) => icon.id), [
      'tx',
      'wy',
      'tx',
      'wy',
    ]);
  });
  for (final selection in ['aggregate', 'tone', 'platform-tone']) {
    testWidgets('全部歌单分页 $selection 分类、重试与去重', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final music = _PagedMusic();
      if (selection == 'tone') music.selectedProvider = 'tone';
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: Recommendations(music: music)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (selection == 'platform-tone') {
        await tester.tap(find.text('测试平台'));
        await tester.pumpAndSettle();
      } else if (selection == 'tone') {
        await tester.tap(find.text('摇滚'));
        await tester.pumpAndSettle();
      }
      music.failPage = true;
      await tester.tap(find.text('查看全部 ›'));
      await tester.pumpAndSettle();
      expect(music.pages[music.pages.length - 2], (
        selection == 'aggregate' ? 'aggregate' : 'tone',
        selection == 'tone' ? 'rock' : 'hot',
        null,
      ));
      expect(find.text('第一页歌单'), findsOneWidget);
      expect(find.text('加载失败，点击重试'), findsOneWidget);
      music.failPage = false;
      await tester.tap(find.text('加载失败，点击重试'));
      await tester.pumpAndSettle();
      expect(find.text('第一页歌单'), findsOneWidget);
      expect(find.text('第二页歌单'), findsOneWidget);
      expect(find.text('加载更多'), findsNothing);
      expect(music.pages[music.pages.length - 2].$3, 'next');
      expect(music.pages.last.$3, 'next');
    });
  }

  for (final width in [320.0, 768.0, 1280.0]) {
    testWidgets('旧版发现交互 $width：分类联动、榜单切换和分页播放', (tester) async {
      tester.view.physicalSize = Size(width, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final music = _Music();
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Recommendations(music: music, wideLayout: width > 600),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('热门歌单A'), findsOneWidget);
      expect(find.text('流行指数榜第一首'), findsOneWidget);
      Future<void> checkFusion(Finder tab) async {
        final merging = find.byWidgetPredicate(
          (widget) => widget is AppGlass && widget.capsules?.length == 2,
        );
        await tester.tap(tab);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(merging, findsOneWidget);
        expect(tester.widget<AppGlass>(merging).clear, isTrue);
        await tester.pumpAndSettle();
        expect(merging, findsNothing);
      }

      await checkFusion(find.text('测试平台'));
      expect(find.text('分类歌单B'), findsOneWidget);
      expect(find.text('热门歌单A'), findsNothing);
      music.failNextRank = true;
      await checkFusion(find.widgetWithText(InkWell, '热歌榜'));
      expect(find.text('热歌榜第一首'), findsOneWidget);
      expect(music.requests, ['aggregate']);
      await tester.tap(find.text('热歌榜第一首'));
      await tester.pumpAndSettle();
      expect(music.played?.title, '热歌榜第一首');
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -700),
      );
      await tester.pumpAndSettle();
      expect(find.text('热歌榜第一首'), findsOneWidget);
      expect(find.byType(SongPlatformBadge), findsWidgets);
      expect(find.text('加载失败，点击重试'), findsOneWidget);
      music.failNextRank = false;
      await tester.ensureVisible(find.text('加载失败，点击重试'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('加载失败，点击重试'));
      await tester.pumpAndSettle();
      expect(find.text('热歌榜第二首'), findsOneWidget);
      expect(music.ranks.last, ('second', 'next'));
      final previous = music.discoveryToken!;
      await music.selectProvider('tone');
      expect(previous.isCancelled, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('摇滚'), findsOneWidget);
      expect(find.text('测试平台'), findsNothing);
      expect(
        find.descendant(
          of: find.widgetWithText(InkWell, '热歌榜'),
          matching: find.byType(PlatformIcon),
        ),
        findsNothing,
      );
      await tester.tap(find.widgetWithText(InkWell, '热歌榜'));
      await tester.pumpAndSettle();
      expect(find.text('热歌榜第一首'), findsOneWidget);
      expect(find.byType(SongPlatformBadge), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('分类与榜单展开、失败重试、查看全部', (tester) async {
    final music = _Music()..fail = true;
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Recommendations(music: music)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多分类'));
    await tester.pumpAndSettle();
    expect(find.text('热门'), findsNWidgets(2));
    await tester.tap(find.byTooltip('收起分类'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('榜单加载失败，点击重试'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final covers = find.byKey(const ValueKey('discovery_chart_skeleton_cover'));
    expect(
      tester.getCenter(find.text('榜单加载失败，点击重试')).dy,
      closeTo(
        (tester.getCenter(covers.first).dy + tester.getCenter(covers.last).dy) /
            2,
        2,
      ),
    );
    music.fail = false;
    await tester.tap(find.text('榜单加载失败，点击重试'));
    await tester.pumpAndSettle();
    expect(find.text('流行指数榜第一首'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('查看全部 ›'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('查看全部 ›'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassSliverAppBar), findsOneWidget);
    expect(find.text('热门歌单A'), findsOneWidget);
  });
}
