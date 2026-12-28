import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/features/music_app_bar.dart';

void main() {
  testWidgets('详情导航固定且列表可滚动到导航下方', (tester) async {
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
    expect(tester.getRect(glass).top, top);
    expect(find.text('歌单详情'), findsOneWidget);
  });
}
