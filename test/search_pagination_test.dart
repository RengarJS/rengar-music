import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PagingController extends MusicController {
  int calls = 0;
  PagingController() {
    sources = [
      const MusicSource(
        id: 's',
        name: '音源',
        version: '',
        author: '',
        pluginId: 'p',
      ),
    ];
    hasSearched = true;
    searchQuery = '歌';
    results = List.generate(
      20,
      (i) =>
          Song(id: '$i', title: '歌曲 $i', artist: '歌手', album: '', source: 's'),
    );
    searchPages.add(results.toList());
    searchNextCursor = 'next';
  }
  @override
  Future<void> loadMoreSearch() async {
    if (searchNextCursor == null) return;
    calls++;
    final page = [
      const Song(
        id: 'next',
        title: '下一页歌曲',
        artist: '歌手',
        album: '',
        source: 's',
      ),
    ];
    searchPages.add(page);
    results = [...results, ...page];
    searchNextCursor = null;
    notifyListeners();
  }
}

class EstimatedPagingController extends PagingController {
  EstimatedPagingController() {
    searchTotalEstimate = 3180;
  }

  @override
  Future<void> loadMoreSearch() async {
    if (searchNextCursor == null) return;
    calls++;
    final number = searchPages.length + 1;
    final page = List.generate(
      20,
      (i) => Song(
        id: '$number-$i',
        title: '第 $number 页歌曲 $i',
        artist: '歌手',
        album: '',
        source: 's',
      ),
    );
    searchPages.add(page);
    results = [...results, ...page];
    searchNextCursor = 'cursor-$number';
    notifyListeners();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('有总数时显示页码并按游标加载目标页', (tester) async {
    final music = EstimatedPagingController();
    final input = TextEditingController(text: '歌');
    addTearDown(music.dispose);
    addTearDown(input.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.pc,
              operatingSystem: 'test',
              operatingSystemVersion: '',
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: AnimatedBuilder(
              animation: music,
              builder: (_, _) =>
                  MusicSearchPage(music: music, controller: input),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('单曲').first);
    await tester.pumpAndSettle();
    expect(find.text('约 3180 首歌曲'), findsOneWidget);
    await tester.ensureVisible(find.text('159'));
    await tester.pumpAndSettle();
    expect(find.text('…'), findsOneWidget);
    expect(find.text('跳至'), findsNothing);
    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    expect(music.calls, 2);
    expect(find.text('第 3 页歌曲 0'), findsOneWidget);
    await tester.ensureVisible(find.text('159'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.text('歌曲 0'), findsOneWidget);
    expect(music.calls, 2);
  });

  for (final type in [DeviceType.pc, DeviceType.mobile, DeviceType.pad]) {
    testWidgets('单曲分页适配 $type', (tester) async {
      final music = PagingController();
      final input = TextEditingController(text: '歌');
      addTearDown(music.dispose);
      addTearDown(input.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AnimatedBuilder(
                animation: music,
                builder: (_, _) =>
                    MusicSearchPage(music: music, controller: input),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('单曲').first);
      await tester.pumpAndSettle();
      expect(find.text('已加载 20 首歌曲'), findsOneWidget);
      if (type == DeviceType.pc) {
        await tester.ensureVisible(find.text('下一页'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('下一页'));
        await tester.pumpAndSettle();
        expect(music.calls, 1);
        expect(find.text('下一页歌曲'), findsOneWidget);
        await tester.tap(find.text('上一页'));
        await tester.pumpAndSettle();
        expect(find.text('歌曲 0'), findsOneWidget);
        expect(music.calls, 1);
      } else {
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
        expect(music.calls, 1);
        expect(music.results.last.title, '下一页歌曲');
        expect(find.text('下一页'), findsNothing);
      }
    });
  }
}
