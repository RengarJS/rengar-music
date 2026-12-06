import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/windows_title_bar.dart';

void main() {
  testWidgets('窗口控制和拖动区域发送对应操作', (tester) async {
    const channel = MethodChannel('rengar_music/window_chrome');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: WindowsTitleBar())),
    );
    await tester.tap(find.bySemanticsLabel('最小化'));
    await tester.tap(find.bySemanticsLabel('最大化或还原'));
    await tester.tap(find.bySemanticsLabel('关闭窗口'));
    await tester.drag(
      find.byKey(const ValueKey('windows_title_drag_area')),
      const Offset(100, 0),
    );
    await tester.pump();
    expect(calls, ['minimize', 'toggleMaximize', 'close', 'startDrag']);
    await tester.pumpAndSettle();
    calls.clear();
    final dragArea = find.byKey(const ValueKey('windows_title_drag_area'));
    await tester.tap(dragArea);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(dragArea);
    await tester.pumpAndSettle();
    expect(calls, ['toggleMaximize']);
  });
}
