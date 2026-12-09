import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/windows_title_bar.dart';

void main() {
  testWidgets('窗口按钮随播放控件隐藏并恢复，鼠标移动会通知播放页', (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    var activityCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WindowsTitleBar(
            controlsVisible: visible,
            onPointerActivity: () => activityCount++,
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(20, 10));
    await tester.pump();
    expect(activityCount, greaterThan(0));

    visible.value = false;
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
      const Offset(0, -1),
    );
    expect(
      find.descendant(
        of: find.byType(WindowsTitleBar),
        matching: find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.ignoring,
        ),
      ),
      findsOneWidget,
    );

    visible.value = true;
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
      Offset.zero,
    );
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
  });
}
