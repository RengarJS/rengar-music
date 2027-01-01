import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/source_import_dialogs.dart';

void main() {
  testWidgets('导入中不能点击背景、返回或重复打开，结束后恢复操作', (tester) async {
    final progress = SourceImportProgress();
    addTearDown(progress.hide);
    var taps = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  taps++;
                  progress.show(context);
                  progress.show(context);
                },
                child: const Text('导入'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('导入'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(SourceImportProgress.visible.value, isTrue);
    expect(find.text('正在导入插件…'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 350));
    expect(taps, 1);
    expect(find.text('正在导入插件…'), findsOneWidget);
    progress.hide();
    progress.hide();
    await tester.pumpAndSettle();
    expect(SourceImportProgress.visible.value, isFalse);
    expect(find.text('正在导入插件…'), findsNothing);
    await tester.tap(find.text('导入'));
    expect(taps, 2);
    progress.hide();
    await tester.pumpAndSettle();
  });
}
