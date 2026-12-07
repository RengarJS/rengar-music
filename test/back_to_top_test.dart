import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/back_to_top.dart';

void main() {
  testWidgets('滚动足够距离后出现按钮，点击后动画返回顶部并隐藏', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackToTop(
            child: ListView.builder(
              controller: controller,
              itemCount: 100,
              itemBuilder: (_, index) =>
                  SizedBox(height: 60, child: Text('$index')),
            ),
          ),
        ),
      ),
    );

    bool buttonVisible() =>
        tester
            .widget<IgnorePointer>(
              find
                  .ancestor(
                    of: find.byTooltip('回到顶部'),
                    matching: find.byType(IgnorePointer),
                  )
                  .first,
            )
            .ignoring ==
        false;

    expect(buttonVisible(), isFalse);
    controller.jumpTo(300);
    await tester.pumpAndSettle();
    expect(buttonVisible(), isFalse);
    controller.jumpTo(900);
    await tester.pumpAndSettle();
    expect(buttonVisible(), isTrue);

    await tester.tap(find.byTooltip('回到顶部'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.offset, greaterThan(0));
    expect(controller.offset, lessThan(900));
    expect(buttonVisible(), isFalse);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(buttonVisible(), isFalse);
  });

  testWidgets('横向列表滚动不会显示按钮', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackToTop(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              controller: controller,
              itemCount: 30,
              itemBuilder: (_, index) => const SizedBox(width: 100),
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(600);
    await tester.pumpAndSettle();
    final ignore = tester.widget<IgnorePointer>(
      find
          .ancestor(
            of: find.byTooltip('回到顶部'),
            matching: find.byType(IgnorePointer),
          )
          .first,
    );
    expect(ignore.ignoring, isTrue);
  });
}
