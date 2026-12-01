import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/collapsing_title_app_bar.dart';

void main() {
  testWidgets('顶部毛玻璃覆盖状态栏并让内容滚动到其后方', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(padding: const EdgeInsets.only(top: 44)),
          child: child!,
        ),
        home: const Scaffold(
          body: SafeArea(
            top: false,
            child: CustomScrollView(
              slivers: [
                CollapsingTitleAppBar(title: '最近播放'),
                SliverToBoxAdapter(
                  child: SizedBox(key: ValueKey('content'), height: 1500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getRect(find.byType(BackdropFilter)).top, 0);
    expect(tester.widget<Text>(find.text('最近播放')).style!.fontSize, 30);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -120));
    await tester.pumpAndSettle();
    final glass = tester.getRect(find.byType(BackdropFilter));
    expect(glass.top, 0);
    expect(glass.height, 44 + kToolbarHeight);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('content'))).dy,
      lessThan(glass.bottom),
    );
    expect(
      tester.getCenter(find.text('最近播放')).dy,
      closeTo(44 + kToolbarHeight / 2, 1),
    );
    expect(tester.widget<Text>(find.text('最近播放')).style!.fontSize, 20);
    expect(
      tester.widget<SliverAppBar>(find.byType(SliverAppBar)).systemOverlayStyle,
      SystemUiOverlayStyle.dark,
    );
  });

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
