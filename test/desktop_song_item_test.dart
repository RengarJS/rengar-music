import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/song_item.dart';

void main() {
  testWidgets('鼠标悬停歌曲时不显示更多操作按钮', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicSongItem(
            actions: [
              SongItemAction(label: '测试操作', icon: Icons.add, onSelected: () {}),
            ],
            child: const ListTile(title: Text('歌曲')),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('歌曲')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('歌曲操作'), findsNothing);
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('鼠标右键打开与长按相同的操作面板', (tester) async {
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
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    await tester.tap(find.text('测试操作'));
    await tester.pumpAndSettle();
    expect(selected, 1);
  });
}
