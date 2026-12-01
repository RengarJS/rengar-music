import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/collapsing_title_app_bar.dart';

void main() {
  testWidgets('长标题收起后居中且不遮挡返回按钮', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const title = '一个非常非常非常非常非常长的歌单名称';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    body: SafeArea(
                      child: CustomScrollView(
                        slivers: [
                          CollapsingTitleAppBar(title: title),
                          SliverToBoxAdapter(child: SizedBox(height: 1500)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -160));
    await tester.pumpAndSettle();

    final titleRect = tester.getRect(find.text(title));
    final backRect = tester.getRect(find.byType(BackButton));
    expect(titleRect.center.dx, closeTo(160, 1));
    expect(titleRect.left, greaterThanOrEqualTo(backRect.right));
    expect(
      tester.widget<Text>(find.text(title)).overflow,
      TextOverflow.ellipsis,
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
  });
}
