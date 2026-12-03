import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/song_item.dart';

void main() {
  testWidgets('鼠标悬停显示操作入口，移入菜单后仍可执行操作', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: MusicSongItem(
                actions: [
                  SongItemAction(
                    label: '测试操作',
                    icon: Icons.add,
                    onSelected: () => selected++,
                  ),
                ],
                child: const ListTile(title: Text('歌曲')),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('歌曲操作'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('歌曲')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('歌曲操作'), findsOneWidget);
    await tester.tap(find.byTooltip('歌曲操作'));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('测试操作')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试操作'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    await mouse.removePointer();
  });

  testWidgets('鼠标右键在歌曲位置打开操作菜单', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicSongItem(
            actions: [
              SongItemAction(
                label: '测试操作',
                icon: Icons.add,
                onSelected: () => selected++,
              ),
            ],
            child: const ListTile(title: Text('歌曲')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试操作'));
    await tester.pumpAndSettle();
    expect(selected, 1);
  });
}
