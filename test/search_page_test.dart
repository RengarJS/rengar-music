import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SearchPageController extends MusicController {
  final queries = <String>[];
  SearchPageController() {
    sources = [
      const MusicSource(
        id: 's',
        name: '音源',
        version: '',
        author: '',
        pluginId: 'p',
      ),
    ];
    searchProviders = [
      const CeruProvider(id: 'mix', name: '聚合', protocols: ['music.search@1']),
      const CeruProvider(id: 'wy', name: '网易云', protocols: ['music.search@1']),
    ];
    selectedProvider = 'mix';
    hasSearched = true;
    searchQuery = '晴天';
    results = [
      const Song(
        id: '1',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        source: 'wy',
        cover: 'http://p1.music.126.net/cover.jpg',
        duration: Duration(seconds: 269),
      ),
    ];
    playlistResults = [
      PlaylistEntry.fromCeru({
        'title': '晴天歌单',
        'ref': {'id': 'p1', 'providerId': 'wy'},
      }, 's'),
    ];
  }
  @override
  Future<void> search(String keyword) async {
    queries.add('$selectedProvider:$keyword');
    hasSearched = true;
    searchQuery = keyword.trim();
    notifyListeners();
  }
}

class PlaylistSearchController extends SearchPageController {
  @override
  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    String? cursor,
  }) async => (<Song>[], null);
}

class InteractionSearchController extends SearchPageController {
  final playedIndices = <int>[];

  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {
    playedIndices.add(index);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('综合搜索结果的横向列表支持鼠标拖动', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final music = SearchPageController()
      ..results = List.generate(
        8,
        (index) => Song(
          id: '$index',
          title: '歌曲 $index',
          artist: '歌手 $index',
          album: '专辑 $index',
          source: 'wy',
        ),
      )
      ..playlistResults = List.generate(
        8,
        (index) => PlaylistEntry.fromCeru({
          'title': '歌单 $index',
          'ref': {'id': 'p$index', 'providerId': 'wy'},
        }, 's'),
      );
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProviderScope(
            child: MusicSearchPage(
              music: music,
              controller: input,
              wideLayout: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final lists = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    expect(lists, findsNWidgets(3));
    for (var index = 0; index < 3; index++) {
      final list = lists.at(index);
      await tester.ensureVisible(list);
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      expect(position.maxScrollExtent, greaterThan(0));
      await tester.drag(
        list,
        const Offset(-250, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('搜索结果滚动时搜索栏保持固定且可操作', (tester) async {
    final music = SearchPageController()
      ..results = List.generate(
        30,
        (index) =>
            Song(id: '$index', title: '歌曲 $index', artist: '歌手', source: 'wy'),
      );
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search_tab_1')));
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField);
    final initialPosition = tester.getTopLeft(searchField);
    final initialSongPosition = tester.getTopLeft(find.text('歌曲 0'));
    final scrollable = find.byKey(const PageStorageKey('music-search'));
    await tester.drag(scrollable, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(searchField), initialPosition);
    expect(find.text('取消'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('歌曲 0')).dy,
      lessThan(initialSongPosition.dy),
    );
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(music.queries, ['mix:晴天']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('搜索历史去重、按最近搜索排序并持久化，最多保留 20 条', () async {
    final music = SearchPageController();
    for (var i = 0; i < 21; i++) {
      await music.addSearchHistory('歌曲 $i');
    }
    await music.addSearchHistory(' 歌曲 5 ');
    await music.addSearchHistory('   ');
    expect(music.searchHistory.length, 20);
    expect(music.searchHistory.first, '歌曲 5');
    expect(music.searchHistory.where((item) => item == '歌曲 5'), hasLength(1));
    expect(music.searchHistory, isNot(contains('歌曲 0')));

    final restored = SearchPageController();
    await restored.loadSearchHistory();
    expect(restored.searchHistory, music.searchHistory);
    music.dispose();
    restored.dispose();
  });

  testWidgets('搜索历史支持重新搜索、删除和清空', (tester) async {
    SharedPreferences.setMockInitialValues({
      'search_history': ['晴天', '夜曲'],
    });
    final music = SearchPageController()..hasSearched = false;
    final input = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('历史搜索'), findsOneWidget);
    await tester.tap(find.byTooltip('删除 夜曲'));
    await tester.pumpAndSettle();
    expect(find.text('夜曲'), findsNothing);
    await tester.tap(find.text('晴天'));
    await tester.pumpAndSettle();
    expect(input.text, '晴天');
    expect(music.queries, ['mix:晴天']);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_tabs')), findsOneWidget);
    music.selectProvider('wy');
    await tester.pumpAndSettle();
    expect(find.text('历史搜索'), findsOneWidget);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('历史搜索'), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getStringList('search_history'),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    input.dispose();
    music.dispose();
  });

  testWidgets('搜索歌单封面与详情页衔接', (tester) async {
    final music = PlaylistSearchController();
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('晴天歌单'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final card = find
        .ancestor(of: find.text('晴天歌单'), matching: find.byType(InkWell))
        .first;
    final source = tester.widget<Hero>(
      find.descendant(of: card, matching: find.byType(Hero)),
    );
    await tester.tap(find.text('晴天歌单'));
    await tester.pumpAndSettle();
    final destination = tester.widget<Hero>(
      find.descendant(
        of: find.byType(PlaylistDetail),
        matching: find.byType(Hero),
      ),
    );
    expect(destination.tag, source.tag);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('搜索结果单击入队、双击播放', (tester) async {
    final music = InteractionSearchController();
    final input = TextEditingController(text: '晴天');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('晴天').last;
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 350));
    expect(music.queue.map((song) => song.title), ['晴天']);
    expect(music.playedIndices, isEmpty);
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 100));
    expect(music.playedIndices, [0]);
    await tester.pumpWidget(const SizedBox.shrink());
    input.dispose();
    music.dispose();
  });

  testWidgets('搜索页在窄屏可显示并提交', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.byType(Image).first);
    expect(image.image, isA<NeteaseArtworkImage>());
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(music.queries, ['mix:晴天']);
    expect(find.byTooltip('清空搜索'), findsOneWidget);
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(input.text, isEmpty);
    expect(find.byTooltip('清空搜索'), findsNothing);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    expect(tester.testTextInput.isVisible, isTrue);
    expect(music.queries, ['mix:晴天']);
    await tester.enterText(find.byType(TextField), '新歌曲');
    await tester.pump();
    expect(find.byTooltip('清空搜索'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    input.dispose();
    music.dispose();
  });

  testWidgets('修改搜索词时保留结果，提交后才搜索新词', (tester) async {
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('4:29'), findsOneWidget);
    input.selection = const TextSelection.collapsed(offset: 1);
    await tester.pump();
    expect(find.text('4:29'), findsOneWidget);

    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(music.hasSearched, isTrue);
    expect(music.results, hasLength(1));
    expect(music.playlistResults, hasLength(1));
    expect(find.text('4:29'), findsOneWidget);
    expect(find.byKey(const ValueKey('search_tabs')), findsOneWidget);

    await tester.enterText(find.byType(TextField), '新歌曲');
    await tester.pumpAndSettle();
    expect(find.text('4:29'), findsOneWidget);
    expect(find.byKey(const ValueKey('search_tabs')), findsOneWidget);
    expect(music.queries, isEmpty);
    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网易云').last);
    await tester.pumpAndSettle();
    expect(music.queries, ['wy:晴天']);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(music.queries, ['wy:晴天', 'wy:新歌曲']);
    expect(find.byKey(const ValueKey('search_tabs')), findsOneWidget);

    await tester.enterText(find.byType(TextField), '修改后的关键词');
    await tester.pumpAndSettle();
    expect(music.hasSearched, isTrue);
    expect(find.byKey(const ValueKey('search_tabs')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('提交空搜索重置结果并显示初始页', (tester) async {
    SharedPreferences.setMockInitialValues({
      'search_history': ['历史关键词'],
    });
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search_tab_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_result_grid')), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(music.hasSearched, isFalse);
    expect(music.searchQuery, isNull);
    expect(music.results, isEmpty);
    expect(music.playlistResults, isEmpty);
    expect(find.byKey(const ValueKey('search_tabs')), findsNothing);
    expect(find.text('历史搜索'), findsOneWidget);
    expect(find.text('历史关键词'), findsOneWidget);
    expect(music.queries, isEmpty);

    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(input.text, isEmpty);
    expect(find.text('历史搜索'), findsOneWidget);
    expect(music.queries, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分类展示搜索结果，切换平台重新搜索', (tester) async {
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('搜索平台'), findsNothing);
    expect(find.text('综合'), findsOneWidget);
    expect(find.text('4:29'), findsOneWidget);
    expect(find.text('6 首歌曲'), findsNothing);
    await tester.tap(find.text('歌手').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_result_grid')), findsOneWidget);
    await tester.tap(find.text('周杰伦').last);
    await tester.pumpAndSettle();
    expect(find.text('来自当前单曲搜索结果'), findsNothing);
    expect(find.text('晴天'), findsNWidgets(2));
    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网易云').last);
    await tester.pumpAndSettle();
    expect(music.queries, ['wy:晴天']);
    expect(find.text('返回综合结果'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    input.dispose();
    music.dispose();
  });

  testWidgets('分类选中背景在目标分类之间滑动', (tester) async {
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final indicator = find.byKey(const ValueKey('search_tab_indicator'));
    final start = tester.getCenter(indicator).dx;
    final target = tester
        .getCenter(find.byKey(const ValueKey('search_tab_2')))
        .dx;
    await tester.tap(find.byKey(const ValueKey('search_tab_2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midway = tester.getCenter(indicator).dx;
    expect(midway, greaterThan(start));
    expect(midway, lessThan(target));
    await tester.pumpAndSettle();
    expect(tester.getCenter(indicator).dx, closeTo(target, 0.01));
    await tester.tap(find.byKey(const ValueKey('search_tab_0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getCenter(indicator).dx, lessThan(target));
    expect(tester.getCenter(indicator).dx, greaterThan(start));
    await tester.pumpAndSettle();
    expect(tester.getCenter(indicator).dx, closeTo(start, 0.01));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分类切换时内容按切换方向滑动', (tester) async {
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final overview = find.byKey(const ValueKey('search_content_0'));
    final origin = tester.getTopLeft(overview).dx;
    await tester.tap(find.byKey(const ValueKey('search_tab_2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final artist = find.byKey(const ValueKey('search_content_2'));
    expect(tester.getTopLeft(artist).dx, greaterThan(origin));
    expect(tester.getTopLeft(overview).dx, lessThan(origin));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search_tab_0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(overview).dx, lessThan(origin));
    expect(tester.getTopLeft(artist).dx, greaterThan(origin));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('搜索分类栏加载时显示骨架且仍可切换，完成后高度不变', (tester) async {
    final music = SearchPageController()
      ..searching = true
      ..playlistSearching = true;
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final tabs = find.byKey(const ValueKey('search_tabs'));
    final initialSize = tester.getSize(tabs);
    final initialPosition = tester.getTopLeft(tabs);
    for (var index = 0; index < 5; index++) {
      expect(
        find.byKey(ValueKey('search_tab_skeleton_$index')),
        findsOneWidget,
      );
    }
    final hiddenLabel = find.ancestor(
      of: find.text('综合'),
      matching: find.byType(Visibility),
    );
    expect(tester.widget<Visibility>(hiddenLabel).visible, isFalse);
    expect(find.bySemanticsLabel('歌单'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search_tab_4')));
    await tester.pump();
    expect(find.byKey(const ValueKey('search_skeleton_4')), findsOneWidget);

    music.searching = false;
    music.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('search_tab_skeleton_4')), findsOneWidget);
    music.playlistSearching = false;
    music.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_tab_skeleton_4')), findsNothing);
    expect(find.text('综合'), findsOneWidget);
    expect(tester.getSize(tabs), initialSize);
    expect(tester.getTopLeft(tabs), initialPosition);
    expect(find.text('晴天歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('各分类展示对应骨架屏，歌单独立加载后切换为网格', (tester) async {
    final music = SearchPageController()
      ..searching = true
      ..playlistSearching = true;
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('search_overview_playlist_skeleton')),
      findsOneWidget,
    );
    for (var tab = 0; tab < 5; tab++) {
      await tester.tap(find.byKey(ValueKey('search_tab_$tab')));
      await tester.pump();
      expect(find.byKey(ValueKey('search_skeleton_$tab')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }
    music.searching = false;
    music.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('search_skeleton_4')), findsOneWidget);
    music.playlistSearching = false;
    music.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('search_skeleton_4')), findsNothing);
    expect(find.byKey(const ValueKey('search_result_grid')), findsOneWidget);
    expect(find.text('晴天歌单'), findsOneWidget);

    for (final tab in [2, 3]) {
      await tester.tap(find.byKey(ValueKey('search_tab_$tab')));
      await tester.pump();
      expect(find.byKey(const ValueKey('search_result_grid')), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('歌手卡片使用同组中可用的歌曲封面，没有封面时显示占位图', (tester) async {
    final music = SearchPageController();
    music.results = [
      const Song(id: '1', title: '歌曲一', artist: '周杰伦', source: 'wy'),
      const Song(
        id: '2',
        title: '歌曲二',
        artist: '周杰伦',
        source: 'wy',
        cover: 'http://p1.music.126.net/cover.jpg',
      ),
      const Song(id: '3', title: '歌曲三', artist: '无封面歌手', source: 'wy'),
    ];
    final input = TextEditingController(text: '歌曲');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    void verifyArtistCards() {
      final artistCard = find
          .ancestor(of: find.text('周杰伦').last, matching: find.byType(InkWell))
          .first;
      final image = tester.widget<Image>(
        find.descendant(of: artistCard, matching: find.byType(Image)),
      );
      expect(
        image.image,
        const NeteaseArtworkImage('http://p1.music.126.net/cover.jpg'),
      );
      final emptyCard = find
          .ancestor(of: find.text('无封面歌手').last, matching: find.byType(InkWell))
          .first;
      expect(
        find.descendant(
          of: emptyCard,
          matching: find.byIcon(Icons.person_rounded),
        ),
        findsOneWidget,
      );
    }

    verifyArtistCards();
    await tester.tap(find.text('歌手').first);
    await tester.pumpAndSettle();
    verifyArtistCards();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('合作歌曲按歌手分别展示，点击歌手能看到合作歌曲', (tester) async {
    final music = SearchPageController()
      ..results = [
        const Song(id: '1', title: '合作歌曲', artist: '周杰伦、歌手乙', source: 'wy'),
        const Song(id: '2', title: '独唱歌曲', artist: '歌手乙', source: 'wy'),
      ];
    final input = TextEditingController(text: '歌曲');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => ProviderScope(
              child: MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search_tab_2')));
    await tester.pumpAndSettle();
    expect(find.text('周杰伦'), findsOneWidget);
    expect(find.text('歌手乙'), findsOneWidget);
    await tester.tap(find.text('歌手乙'));
    await tester.pumpAndSettle();
    expect(find.text('合作歌曲'), findsOneWidget);
    expect(find.text('独唱歌曲'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('宽布局搜索网格随可用宽度调整，手机保留两列', (tester) async {
    final music = SearchPageController();
    final input = TextEditingController(text: '晴天');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> showSearch(bool wide, double width) async {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProviderScope(
              child: MusicSearchPage(
                key: ValueKey(wide),
                music: music,
                controller: input,
                wideLayout: wide,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('search_tab_2')));
      await tester.pumpAndSettle();
    }

    int columns() =>
        (tester
                    .widget<GridView>(
                      find.byKey(const ValueKey('search_result_grid')),
                    )
                    .gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;

    await showSearch(true, 1800);
    expect(columns(), 9);
    await showSearch(true, 1200);
    expect(columns(), 6);
    tester.view.physicalSize = const Size(600, 800);
    await tester.pumpAndSettle();
    expect(columns(), 3);
    await showSearch(false, 1200);
    expect(columns(), 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
