import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/widgets/pagination.dart';

void main() {
  testWidgets('悬停省略号可选择两侧隐藏页，输入框可跳页', (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Pagination(
              page: 9,
              totalPages: 100,
              onPageChanged: selected.add,
            ),
          ),
        ),
      ),
    );
    final inputRender = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    final pageText = find.byWidgetPredicate(
      (widget) => widget is Text && widget.data == '9',
    );
    final pageRender = tester.renderObject<RenderParagraph>(
      find.descendant(of: pageText, matching: find.byType(RichText)),
    );
    const selection = TextSelection(baseOffset: 0, extentOffset: 1);
    final inputBox = inputRender
        .getBoxesForSelection(selection)
        .single
        .toRect();
    final pageBox = pageRender.getBoxesForSelection(selection).single.toRect();
    expect(
      inputRender.localToGlobal(inputBox.center).dy,
      closeTo(pageRender.localToGlobal(pageBox.center).dy, 0.5),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    final gaps = find.text('…');
    expect(gaps, findsNWidgets(2));
    await mouse.moveTo(tester.getCenter(gaps.first));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('2')));
    await tester.pump();
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(selected, [2]);
    await mouse.moveTo(tester.getCenter(gaps.last));
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);
    await tester.tap(find.text('12'));
    await tester.pumpAndSettle();
    expect(selected, [2, 12]);
    await tester.enterText(find.byType(EditableText), '50');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();
    expect(selected, [2, 12, 50]);
    await mouse.removePointer();
  });
}
