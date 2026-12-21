import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/source_import_dialogs.dart';

void main() {
  for (final size in [const Size(320, 640), const Size(1200, 800)]) {
    testWidgets('导入弹窗适配 $size 并返回选择和地址', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool? choice;
      String? url;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(AppThemeColor.lavender, Brightness.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  choice = await showDialog<bool>(
                    context: context,
                    builder: (_) => const SourceImportChoiceDialog(),
                  );
                  if (!context.mounted || choice != true) return;
                  url = await showDialog<String>(
                    context: context,
                    builder: (_) => const RemoteSourceImportDialog(),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('从本地导入'), findsOneWidget);
      await tester.tap(find.text('从远程导入'));
      await tester.pumpAndSettle();
      expect(choice, isTrue);
      expect(find.text('https://'), findsNothing);

      if (size.width == 320) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.byType(TextField),
        ' https://example.com/a.json ',
      );
      await tester.tap(find.text('导入'));
      await tester.pumpAndSettle();
      expect(url, 'https://example.com/a.json');
      expect(tester.takeException(), isNull);
    });
  }
}
