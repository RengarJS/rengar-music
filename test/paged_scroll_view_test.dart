import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/widgets/paged_scroll_view.dart';

void main() {
  testWidgets('下拉刷新不触发下一页', (tester) async {
    var refreshes = 0;
    var pages = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PagedScrollView(
            loading: false,
            failed: false,
            onRefresh: () async {
              refreshes++;
            },
            onLoadMore: () async {
              pages++;
            },
            slivers: const [SliverToBoxAdapter(child: SizedBox(height: 1500))],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    expect(pages, 0);
  });
}
