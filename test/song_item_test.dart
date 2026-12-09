import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/features/song_item.dart';

void main() {
  Widget appFor(DeviceType type, VoidCallback onSelected) => ProviderScope(
    overrides: [
      deviceInfoProvider.overrideWithValue(
        AppDeviceInfo(
          type: type,
          operatingSystem: 'test',
          operatingSystemVersion: 'test',
        ),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 100,
            child: MusicSongItem(
              actionsBuilder: (_) => [
                SongItemAction(
                  label: '播放',
                  icon: Icons.play_arrow,
                  onSelected: onSelected,
                ),
              ],
              child: const Text('歌曲'),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('电脑右键在鼠标附近打开菜单并执行操作', (tester) async {
    var selected = false;
    await tester.pumpWidget(appFor(DeviceType.pc, () => selected = true));
    const position = Offset(300, 280);
    await tester.tapAt(
      position,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    final item = find.byType(PopupMenuItem<SongItemAction>);
    expect(item, findsOneWidget);
    final rect = tester.getRect(item);
    expect((rect.left - position.dx).abs(), lessThan(20));
    expect((rect.top - position.dy).abs(), lessThan(20));
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
  });

  testWidgets('电脑长按不打开歌曲操作菜单', (tester) async {
    await tester.pumpWidget(appFor(DeviceType.pc, () {}));
    await tester.longPress(find.text('歌曲'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(PopupMenuItem<SongItemAction>), findsNothing);
  });

  testWidgets('切换歌曲或复用列表行时不阻止播放', (tester) async {
    final taps = <String>[];
    Widget rows(String first) => ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MusicSongItem(
                tapIdentity: first,
                onTap: () => taps.add(first),
                child: Text(first),
              ),
              MusicSongItem(
                tapIdentity: '第二首',
                onTap: () => taps.add('第二首'),
                child: const Text('第二首'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpWidget(rows('第一首'));
    await tester.tap(find.text('第一首'));
    await tester.tap(find.text('第二首'));
    await tester.pumpWidget(rows('第三首'));
    await tester.tap(find.text('第三首'));
    expect(taps, ['第一首', '第二首', '第三首']);
  });

  for (final type in [DeviceType.mobile, DeviceType.pad]) {
    testWidgets('$type 长按和右键继续使用底部菜单', (tester) async {
      var selections = 0;
      await tester.pumpWidget(appFor(type, () => selections++));
      await tester.longPress(find.text('歌曲'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('播放'));
      await tester.pumpAndSettle();

      await tester.tapAt(
        const Offset(300, 280),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('播放'));
      await tester.pumpAndSettle();
      expect(selections, 2);
    });
  }
}
