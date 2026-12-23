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
      await tester.tap(find.widgetWithText(ChoiceChip, '专辑'));
      await tester.pumpAndSettle();
      expect(find.text('加载更多'), findsNothing);
      expect(find.text('专辑C'), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.text('专辑A'), findsOneWidget);
      expect(find.text('专辑C'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 1500));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '精选'));
      await tester.pumpAndSettle();
      expect(find.text('专辑C'), findsNothing);
      expect(find.text('精选B'), findsOneWidget);
      expect(find.text('专辑A'), findsNothing);
    });
  }
}
