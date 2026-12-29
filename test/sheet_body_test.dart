import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/sheet_header.dart';

void main() {
  testWidgets('底部弹窗保持统一高度，内容滚动时标题固定', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => SheetBody(
                    child: Column(
                      children: [
                        const SheetHeader(title: '更多'),
                        Expanded(
                          child: ListView(
                            children: [
                              for (var i = 0; i < 30; i++)
                                ListTile(title: Text('$i')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SheetBody)).height, 450);
    final header = tester.getRect(find.text('更多'));
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('更多')), header);
    expect(find.text('0'), findsNothing);
  });
}
