import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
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
      capabilities: ['search', 'discover'],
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
      MaterialApp(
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
    final indicator = find.byKey(const ValueKey('search_tab_indicator'));
    final artist = find.byKey(const ValueKey('search_tab_2'));
    await tester.tap(artist);
    await tester.pumpAndSettle();
    expect(tester.getCenter(indicator), tester.getCenter(artist));
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('乙'), findsOneWidget);
    final avatar = find.byIcon(Icons.person_rounded);
    final initialSize = tester.getSize(avatar.first).width;
    await tester.tap(find.text('甲'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final middleSize = tester.getSize(avatar).width;
    expect(middleSize, lessThan(initialSize));
    await tester.pumpAndSettle();
    expect(tester.getSize(avatar).width, lessThan(middleSize));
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
    final album = find.byIcon(Icons.album_rounded);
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
              (w) => w is Semantics && w.properties.label == '正在加载${label}搜索结果',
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
  }
}
