import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/platform_widgets.dart';

void main() {
  testWidgets('顶栏搜索历史随焦点和输入显示，可删除、清空和选择', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    final history = ['第一首', '第二首'];
    String? submitted;
    var loaded = 0;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  SizedBox(
                    width: 360,
                    child: MusicSearchBar(
                      compact: true,
                      providers: const [],
                      selectedProvider: null,
                      onPlatformSelected: (_) {},
                      controller: controller,
                      focusNode: focus,
                      history: List.of(history),
                      onHistoryFocus: () => loaded++,
                      onHistoryRemove: (value) =>
                          setState(() => history.remove(value)),
                      onHistoryClear: () => setState(history.clear),
                      onSubmitted: (value) {
                        submitted = value;
                        focus.unfocus();
                      },
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      key: const ValueKey('outside'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('历史搜索'), findsNothing);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(loaded, greaterThan(0));
    expect(find.text('第一首'), findsOneWidget);
    expect(find.text('第二首'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'a');
    await tester.pumpAndSettle();
    expect(find.text('历史搜索'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('历史搜索'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('outside')));
    await tester.pumpAndSettle();
    expect(find.text('历史搜索'), findsNothing);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除 第一首'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(history, ['第二首']);
    expect(find.text('历史搜索'), findsOneWidget);
    await tester.tap(find.text('第二首'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(submitted, '第二首');
    expect(controller.text, '第二首');
    expect(find.text('历史搜索'), findsNothing);

    controller.clear();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(history, isEmpty);
    expect(find.text('历史搜索'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    focus.dispose();
  });
}
