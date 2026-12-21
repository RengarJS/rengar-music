import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:rengar_music/features/widgets/pagination.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

void main() {
  for (final device in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
    testWidgets('$device 按搜索分类切换分页控件', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = TextEditingController(text: '测试');
      final music = MusicController(player: _Player())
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
              body: MusicSearchPage(music: music, controller: controller),
            ),
          ),
        ),
      );
      final more = device == DeviceType.pc
          ? find.byType(Pagination)
          : find.text('加载更多');
      await tester.tap(find.widgetWithText(ChoiceChip, '专辑'));
      await tester.pumpAndSettle();
      expect(more, findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '精选'));
      await tester.pumpAndSettle();
      expect(more, findsNothing);
      expect(find.text('精选B'), findsOneWidget);
      expect(find.text('专辑A'), findsNothing);
    });
  }
}
