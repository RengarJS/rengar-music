import 'package:rengar_music/core/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/features/music_app_bar.dart';

void main() {
  testWidgets('手机二级页圆形内凹返回键能返回首页', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(AppThemeColor.lavender, Brightness.light),
          home: const Scaffold(),
        ),
      ),
    );
    Navigator.of(tester.element(find.byType(Scaffold))).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            Scaffold(appBar: musicAppBar(context, title: '详情')),
      ),
    );
    await tester.pumpAndSettle();
    final back = find.byType(BackButton);
    final icon = find.descendant(of: back, matching: find.byType(AppGlass));
    expect(tester.getSize(icon), const Size.square(34));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('详情'), findsNothing);
  });

  testWidgets('详情导航上滑收起、反向滚动重新显示', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                const GlassSliverAppBar(title: '歌单详情'),
                SliverList.builder(
                  itemCount: 30,
                  itemBuilder: (_, index) =>
                      SizedBox(height: 60, child: Text('歌曲 $index')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final bar = find.byType(SliverAppBar);
    final glass = find.descendant(of: bar, matching: find.byType(AppGlass));
    final top = tester.getRect(glass).top;
    expect(
      find.descendant(of: bar, matching: find.byType(AppGlass)),
      findsOneWidget,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('歌单详情').hitTestable(), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(tester.getRect(glass).top, top);
    expect(find.text('歌单详情'), findsOneWidget);
  });
  for (final width in [390.0, 900.0]) {
    testWidgets('独立列表滚动时导航收起并恢复 $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ScrollingPageBar(
                  bar: musicAppBar(context, title: '设置')!,
                  child: ListView.builder(
                    primary: false,
                    itemCount: 60,
                    itemBuilder: (_, i) => ListTile(title: Text('条目 $i')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final title = find.text('设置').hitTestable();
      expect(title, findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
    });
  }
}
