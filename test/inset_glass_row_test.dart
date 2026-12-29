import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/inset_glass_row.dart';

void main() {
  testWidgets('内凹胶囊贴合不同宽度的按钮，取消选择时消失', (tester) async {
    Future<void> select(int index) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Center(
              child: InsetGlassRow(
                selectedIndex: index,
                spacing: 17,
                children: const [
                  SizedBox(width: 60, height: 40),
                  SizedBox(key: ValueKey('wide'), width: 110, height: 40),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await select(0);
    expect(tester.getSize(find.byType(AppGlass)).width, 60);
    await select(1);
    expect(
      tester.getRect(find.byType(AppGlass)),
      tester.getRect(find.byKey(const ValueKey('wide'))),
    );
    await select(-1);
    expect(find.byType(AppGlass), findsNothing);
  });
}
