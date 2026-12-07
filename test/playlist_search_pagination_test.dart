import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PlaylistPagingController extends MusicController {
  int calls = 0;
  PlaylistPagingController({bool estimate = true}) {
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
    playlistResults = List.generate(20, (i) => entry('歌单 $i', '$i'));
    playlistSearchPages.add(playlistResults.toList());
    playlistSearchNextCursor = 'next';
    if (estimate) playlistSearchTotalEstimate = 40;
  }
  PlaylistEntry entry(String title, String id) => PlaylistEntry.fromCeru({
    'title': title,
    'ref': {'id': id, 'providerId': 's'},
  }, 's');
  @override
  Future<void> loadMorePlaylistSearch() async {
    if (playlistSearchNextCursor == null) return;
    calls++;
    final page = [entry('第二页歌单', 'next')];
    playlistSearchPages.add(page);
    playlistResults = [...playlistResults, ...page];
    playlistSearchNextCursor = null;
    notifyListeners();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final type in [DeviceType.pc, DeviceType.mobile, DeviceType.pad]) {
    testWidgets('歌单分页适配 $type', (tester) async {
      final music = PlaylistPagingController();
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
      await tester.tap(find.byKey(const ValueKey('search_tab_4')));
      await tester.pumpAndSettle();
      if (type == DeviceType.pc) {
        await tester.ensureVisible(find.text('2'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2'));
        await tester.pumpAndSettle();
        expect(find.text('第二页歌单'), findsOneWidget);
        await tester.ensureVisible(find.text('1'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1'));
        await tester.pumpAndSettle();
        expect(find.text('歌单 0'), findsOneWidget);
      } else {
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -5000),
        );
        await tester.pumpAndSettle();
        expect(music.playlistResults.last.title, '第二页歌单');
      }
      expect(music.calls, 1);
    });
  }
}
