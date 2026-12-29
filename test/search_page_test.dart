import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _SearchMusic extends MusicController {
  _SearchMusic() : super(player: _Player());

  void refreshResults() => notifyListeners();

  List<String> played = [];

  @override
  Future<void> play(
    Song song, {
    List<Song>? songs,
    PlaylistEntry? playlist,
    String? cursor,
    String? localPlaylistId,
    Map<(String, String, String?), DownloadTask>? localDownloads,
  }) async {
    expect(song, same(songs!.first));
    played = songs.map((track) => track.title).toList();
  }

  @override
  Future<void> loadSearchPage(SearchSection section) async {
    section.pages.add([
      {'id': 'c', 'title': '专辑C'},
    ]);
    section.nextCursor = null;
    notifyListeners();
  }
}

void main() {
  testWidgets('聚合入口可切换真实平台和旧音源', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const provider = PluginProvider(
      id: 'tone',
      name: '测试平台',
      capabilities: ['search', 'discover', 'music.resolve'],
    );
    const old = MusicSource(
      id: 'old',
      name: '旧音源',
      version: '1',
      author: '',
      pluginId: 'old',
      platforms: [provider],
    );
    const aggregate = MusicSource(
      id: 'new',
      name: '新音源',
      version: '1',
      author: '',
      pluginId: 'new',
      platforms: [provider],
      aggregate: PluginProvider(
        id: PluginProvider.aggregateId,
        name: '聚合',
        capabilities: ['search', 'discover'],
      ),
    );
    final music = MusicController(player: _Player())
      ..sources = [old, aggregate];
    addTearDown(music.dispose);
    await music.selectSource(aggregate);
    expect(music.selectedProvider, 'aggregate');
    expect(music.recommendationProviders.map((p) => p.id), [
      'aggregate',
      'tone',
    ]);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: music,
              builder: (_, _) => MusicSearchBar(
                providers: music.searchProviders,
                selectedProvider: music.selectedProvider,
                onPlatformSelected: music.selectProvider,
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<PlatformIcon>(find.byType(PlatformIcon)).id,
      'aggregate',
    );
    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试平台'));
    await tester.pumpAndSettle();
    expect(music.selectedProvider, 'tone');
    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('聚合'));
    await tester.pumpAndSettle();
    expect(music.selectedProvider, 'aggregate');
    await music.selectSource(old);
    await tester.pumpAndSettle();
    expect(music.selectedProvider, 'tone');
    expect(music.searchProviders.map((p) => p.id), ['tone']);
  });

  testWidgets('单曲分组按歌手去重，同名专辑按歌手区分', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = TextEditingController(text: '测试');
    final types = SearchType.parse([
      {'type': 'song'},
      for (final type in ['artist', 'album'])
        {'type': type, 'fromSongs': true, 'paginated': false},
      {'type': 'playlist'},
    ]);
    final music = _SearchMusic()
      ..sources = [
        const MusicSource(
          id: 'demo',
          name: '测试',
          version: '1',
          author: '',
          pluginId: 'demo',
          platforms: [
            PluginProvider(
              id: 'tone',
              name: '测试',
              capabilities: ['search', 'music.resolve'],
            ),
          ],
        ),
      ]
      ..hasSearched = true
      ..searchSections = [
        for (final t in types) SearchSection(t, 'demo', 'tone'),
      ];
    music.searchSections.first.pages.add([
      for (final i in [1, 2])
        {
          'id': '$i',
          'title': '歌曲$i',
          'artists': ['甲', if (i == 2) '乙'],
          'album': '同名',
          'provider': 'tone',
        },
    ]);
    addTearDown(controller.dispose);
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MusicSearchPage(music: music, controller: controller),
          ),
        ),
      ),
    );
    final tabs = find.byKey(const ValueKey('search_tabs'));
    expect(tester.getSize(tabs).width, 560);
    expect(
      tester.getCenter(tabs).dx,
      tester.getCenter(find.byType(MusicSearchPage)).dx,
    );
    final indicator = find.byKey(const ValueKey('search_tab_indicator'));
    Future<void> checkPlayAll(List<String> titles) async {
      music.played = [];
      await tester.tap(find.text('播放全部'));
      expect(music.played, titles);
    }

    await checkPlayAll(['歌曲1', '歌曲2']);
    await tester.tap(find.byKey(const ValueKey('search_tab_1')));
    await tester.pumpAndSettle();
    await checkPlayAll(['歌曲1', '歌曲2']);
    final artist = find.byKey(const ValueKey('search_tab_2'));
    await tester.tap(artist);
    await tester.pumpAndSettle();
    expect(tester.getCenter(indicator), tester.getCenter(artist));
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('乙'), findsOneWidget);
    final avatar = find.byIcon(SolarIconsOutline.userRounded);
    final initialSize = tester.getSize(avatar.first).width;
    await tester.tap(find.text('甲'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final middleSize = tester.getSize(avatar).width;
    expect(middleSize, lessThan(initialSize));
    await tester.pumpAndSettle();
    expect(tester.getSize(avatar).width, lessThan(middleSize));
    await checkPlayAll(['歌曲1', '歌曲2']);
    expect(find.text('歌曲1'), findsOneWidget);
    expect(find.text('歌曲2'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final back = tester.getRect(find.byTooltip('返回歌手列表'));
    final cover = tester.getRect(
      find.ancestor(of: avatar, matching: find.byType(ClipRRect)).first,
    );
    expect(back.right, lessThanOrEqualTo(cover.left));
    expect(
      cover.right,
      lessThan(
        tester
            .getTopLeft(
              find
                  .descendant(
                    of: find.byType(FractionalTranslation),
                    matching: find.text('甲'),
                  )
                  .last,
            )
            .dx,
      ),
    );
    final smallSize = tester.getSize(avatar).width;
    await tester.tap(find.byTooltip('返回歌手列表'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(avatar).width, greaterThan(smallSize));
    expect(tester.getSize(avatar).width, lessThan(initialSize));
    await tester.pumpAndSettle();
    expect(find.text('乙'), findsOneWidget);
    expect(find.text('歌曲1'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('search_tab_3')));
    await tester.pumpAndSettle();
    expect(find.text('同名'), findsNWidgets(2));
    expect(find.text('甲、乙'), findsOneWidget);
    await tester.tap(find.text('同名').last);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('歌曲2'), findsOneWidget);
    expect(find.text('歌曲1'), findsNothing);
    final album = find.byIcon(SolarIconsOutline.vinyl);
    await checkPlayAll(['歌曲2']);
    final smallAlbum = tester.getSize(album).width;
    await tester.tap(find.byTooltip('返回专辑列表'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(album).width, greaterThan(smallAlbum));
    await tester.pumpAndSettle();
    expect(find.text('同名'), findsNWidgets(2));
    music.searchSections.first.pages.add([
      for (var i = 0; i < 10; i++)
        {
          'id': 'extra$i',
          'title': '单曲$i',
          'artists': ['歌手$i'],
          'provider': 'tone',
        },
    ]);
    await tester.tap(artist);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -460));
    await tester.pumpAndSettle();
    final label = find.text('歌手0');
    final before = tester.getCenter(label);
    await tester.tap(label);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回歌手列表'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(label), before);
  });

  for (final device in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
    testWidgets('$device 搜索失败时重试文字居中且保留骨架高度', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = TextEditingController(text: '测试');
      final music = _SearchMusic()
        ..sources = [
          const MusicSource(
            id: 'demo',
            name: '测试',
            version: '1',
            author: '',
            pluginId: 'demo',
          ),
        ]
        ..hasSearched = true
        ..searchSections = [
          SearchSection(
            const SearchType('song', '单曲', 'song', true),
            'demo',
            'tone',
          ),
          SearchSection(
            const SearchType('playlist', '歌单', 'playlist', true),
            'demo',
            'tone',
          ),
        ];
      addTearDown(controller.dispose);
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: device,
                operatingSystem: 'test',
                operatingSystemVersion: 'test',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListenableBuilder(
                listenable: music,
                builder: (_, _) =>
                    MusicSearchPage(music: music, controller: controller),
              ),
            ),
          ),
        ),
      );
      final centers = [
        for (final label in ['单曲', '歌单'])
          tester.getCenter(
            find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == '正在加载$label搜索结果',
            ),
          ),
      ];
      for (final section in music.searchSections) {
        section.failed = true;
      }
      music.refreshResults();
      await tester.pumpAndSettle();
      for (final (index, center) in centers.indexed) {
        expect(tester.getCenter(find.text('加载失败，重试').at(index)), center);
      }
    });

    testWidgets('$device 搜索滚动到底部自动追加下一页', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = TextEditingController(text: '测试');
      final music = _SearchMusic()
        ..sources = [
          const MusicSource(
            id: 'demo',
            name: '测试',
            version: '1',
            author: '',
            pluginId: 'demo',
          ),
        ]
        ..hasSearched = true
        ..searchSections = [
          SearchSection(
              const SearchType('album', '专辑', 'album', true),
              'demo',
              'tone',
            )
            ..pages.add([
              {'id': 'a', 'title': '专辑A'},
              for (var i = 0; i < 20; i++) {'id': '$i', 'title': '专辑$i'},
            ])
            ..nextCursor = '2',
          SearchSection(
              const SearchType('pick', '精选', 'item', false),
              'demo',
              'tone',
            )
            ..pages.add([
              {'id': 'b', 'title': '精选B'},
            ]),
        ];
      addTearDown(controller.dispose);
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: device,
                operatingSystem: 'test',
                operatingSystemVersion: 'test',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListenableBuilder(
                listenable: music,
                builder: (_, _) =>
                    MusicSearchPage(music: music, controller: controller),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('search_tab_1')));
      await tester.pumpAndSettle();
      expect(find.text('加载更多'), findsNothing);
      expect(find.text('专辑C'), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -8000));
      await tester.pumpAndSettle();
      expect(find.text('专辑A'), findsOneWidget);
      expect(find.text('专辑C'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 8000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('search_tab_2')));
      await tester.pumpAndSettle();
      expect(find.text('专辑C'), findsNothing);
      expect(find.text('精选B'), findsOneWidget);
      expect(find.text('专辑A'), findsNothing);
    });

    testWidgets('$device 切换到其他页面再返回搜索页保留数据、激活分类、滚动位置和分组详情', (tester) async {
      SharedPreferences.setMockInitialValues({});
      const provider = PluginProvider(
        id: 'tone',
        name: '测试平台',
        capabilities: ['search'],
      );
      final types = SearchType.parse([
        {'type': 'song'},
        {'type': 'artist', 'fromSongs': true, 'paginated': false},
        {'type': 'album'},
        {'type': 'playlist'},
      ]);
      final music = _SearchMusic()
        ..sources = [
          const MusicSource(
            id: 'demo',
            name: '测试音源',
            version: '1',
            author: '',
            pluginId: 'demo',
            platforms: [provider],
          ),
        ]
        ..searchProviders = [provider]
        ..selectedProvider = 'tone'
        ..hasSearched = true
        ..searchQuery = '周杰伦'
        ..searchSections = [
          for (final t in types) SearchSection(t, 'demo', 'tone'),
        ];
      music.searchSections[0].pages.add([
        for (final i in [1, 2])
          {
            'id': '$i',
            'title': '歌曲$i',
            'artists': ['甲', if (i == 2) '乙'],
            'album': '同名',
            'provider': 'tone',
          },
      ]);
      music.searchSections[2].pages.add([
        for (var i = 0; i < 20; i++) {'id': 'alb-$i', 'title': '专辑$i'},
      ]);
      music.searchSections[3].pages.add([
        {'id': 'pl-1', 'title': '歌单1', 'provider': 'tone'},
      ]);
      final theme = AppThemeController();
      final notifications = GlobalNotificationController();
      addTearDown(music.dispose);
      addTearDown(theme.dispose);
      addTearDown(notifications.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: device,
                operatingSystem: device == DeviceType.pc ? 'macos' : 'ios',
                operatingSystemVersion: '15.0',
              ),
            ),
            musicControllerOverrideProvider.overrideWithValue(music),
          ],
          child: MaterialApp(
            builder: (context, child) => GlobalNotifications(
              controller: notifications,
              child: child ?? const SizedBox.shrink(),
            ),
            home: MusicHome(themeController: theme),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavbarLayout), findsOneWidget);
      Future<void> openSearch() async {
        if (device != DeviceType.mobile &&
            find.byType(MusicSearchBar).evaluate().isEmpty) {
          await tester.tap(
            find.descendant(
              of: find.byType(MusicSidebarNavigation),
              matching: find.text("发现"),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tester.tap(
          device == DeviceType.mobile
              ? find.text("搜索歌曲或歌手").first
              : find.byType(MusicSearchBar).first,
        );
        await tester.pumpAndSettle();
      }

      Future<void> switchToOtherPage() async {
        if (device == DeviceType.mobile) {
          await tester.tap(find.text("取消"));
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.descendant(
            of: device == DeviceType.mobile
                ? find.byType(NavigationBar)
                : find.byType(MusicSidebarNavigation),
            matching: find.text("歌单"),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 1. 打开搜索页，切换到「专辑」分类并向下滚动
      await openSearch();
      expect(
        find.byType(NavbarLayout),
        device == DeviceType.mobile ? findsNothing : findsOneWidget,
      );
      final albumTab = find.byKey(const ValueKey('search_tab_3'));
      await tester.tap(albumTab);
      await tester.pumpAndSettle();
      expect(find.text('专辑0'), findsOneWidget);
      expect(find.text('歌曲1'), findsNothing);

      final searchScroll = find.descendant(
        of: find.byType(MusicSearchPage),
        matching: find.byType(CustomScrollView),
      );
      await tester.drag(searchScroll, const Offset(0, -500));
      await tester.pumpAndSettle();
      final savedOffset = tester
          .widget<CustomScrollView>(searchScroll)
          .controller!
          .offset;
      expect(savedOffset, greaterThan(0));

      // 2. 切换到「歌单」页面后再返回搜索页，验证激活分类、数据和滚动位置均保留
      await switchToOtherPage();
      await openSearch();
      expect(
        tester.widget<CustomScrollView>(searchScroll).controller!.offset,
        closeTo(savedOffset, 1.0),
      );
      expect(find.text('歌曲1'), findsNothing);
      await tester.drag(searchScroll, const Offset(0, 600));
      await tester.pumpAndSettle();
      final indicator = find.byKey(const ValueKey('search_tab_indicator'));
      expect(tester.getCenter(indicator), tester.getCenter(albumTab));
      expect(find.text('专辑0'), findsOneWidget);

      // 3. 进入歌手分组详情，切换页面后再返回，验证详情保留且可正常返回列表
      final artistTab = find.byKey(const ValueKey('search_tab_2'));
      await tester.tap(artistTab);
      await tester.pumpAndSettle();
      await tester.tap(find.text('甲'));
      await tester.pumpAndSettle();
      expect(find.text('歌曲1'), findsOneWidget);
      expect(find.text('歌曲2'), findsOneWidget);

      await switchToOtherPage();
      await openSearch();
      expect(tester.getCenter(indicator), tester.getCenter(artistTab));
      expect(find.text('歌曲1'), findsOneWidget);
      expect(find.text('歌曲2'), findsOneWidget);

      await tester.tap(find.byTooltip('返回歌手列表'));
      await tester.pumpAndSettle();
      expect(find.text('乙'), findsOneWidget);
      expect(find.text('歌曲1'), findsNothing);

      // 4. 清空搜索后重置激活分类与滚动偏移
      music.clearSearch();
      await tester.pumpAndSettle();
      expect(music.searchSelectedTab, 0);
      expect(music.searchScrollOffset, 0);
      expect(music.searchGroup, isNull);
    });
  }
}
