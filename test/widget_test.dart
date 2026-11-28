import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('三个主页面都能进入搜索，设置和音源仍可访问', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RengarApp());
    await tester.pumpAndSettle();

    expect(find.text('发现好音乐'), findsOneWidget);
    for (final tab in ['推荐', '歌单', '我的']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('搜索歌曲或歌手'));
      await tester.pumpAndSettle();
      expect(find.text('搜索音乐'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      if (tab == '推荐') {
        await tester.enterText(find.byType(TextField), '测试歌曲');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('请先导入澜音插件'), findsOneWidget);
        await tester.tap(find.text('前往音源'));
        await tester.pumpAndSettle();
        expect(find.text('导入本地音源'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('搜索服务'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('音源管理'));
    await tester.pumpAndSettle();
    expect(find.text('导入本地音源'), findsOneWidget);
  });
}
