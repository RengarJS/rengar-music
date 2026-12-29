import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:rengar_music/features/source_import_dialogs.dart';

MusicSource _adapter(int index) => MusicSource(
  id: 'adapter-$index',
  name: '协议适配器 $index',
  version: '2.0.$index',
  author: 'Rengar',
  pluginId: 'rengar.adapter.sample-$index',
  isAdapter: true,
);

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
        ProviderScope(
          child: MaterialApp(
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
        ' https://example.com/a.js ',
      );
      await tester.tap(find.text('导入'));
      await tester.pumpAndSettle();
      expect(url, 'https://example.com/a.js');
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(320, 640),
    const Size(640, 360),
    const Size(1200, 800),
  ]) {
    testWidgets('协议适配器弹窗在 $size 下支持局部滚动并返回选择', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapters = List.generate(12, _adapter);
      MusicSource? selected;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(AppThemeColor.lavender, Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    selected = await showDialog<MusicSource>(
                      context: context,
                      builder: (_) => AdapterChoiceDialog(adapters: adapters),
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('选择协议适配器'), findsOneWidget);
      expect(find.text('协议适配器 0'), findsOneWidget);
      expect(find.text('2.0.0'), findsOneWidget);
      expect(find.text('rengar.adapter.sample-0'), findsOneWidget);

      final titleBefore = tester.getTopLeft(find.text('选择协议适配器'));
      final noticeBefore = tester.getTopLeft(
        find.text('无法直接识别此文件。所选适配器将读取完整脚本，请只选择信任的适配器。'),
      );
      final cancelBefore = tester.getTopLeft(find.text('取消'));

      final scrollable = find.descendant(
        of: find.byType(AdapterChoiceDialog),
        matching: find.byType(Scrollable),
      );
      expect(scrollable, findsOneWidget);
      final state = tester.state<ScrollableState>(scrollable);
      expect(state.position.maxScrollExtent, greaterThan(0));

      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pumpAndSettle();

      // Title, security notice, and cancel action stay pinned during local scroll.
      expect(tester.getTopLeft(find.text('选择协议适配器')), titleBefore);
      expect(
        tester.getTopLeft(find.text('无法直接识别此文件。所选适配器将读取完整脚本，请只选择信任的适配器。')),
        noticeBefore,
      );
      expect(tester.getTopLeft(find.text('取消')), cancelBefore);

      await tester.tap(find.text('协议适配器 11'));
      await tester.pumpAndSettle();
      expect(selected?.pluginId, 'rengar.adapter.sample-11');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('协议适配器弹窗单个选项与取消正常返回', (tester) async {
    MusicSource? selected = _adapter(0);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(AppThemeColor.lavender, Brightness.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await showDialog<MusicSource>(
                    context: context,
                    builder: (_) =>
                        AdapterChoiceDialog(adapters: [_adapter(0)]),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byType(AdapterChoiceDialog),
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
      0,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
    expect(tester.takeException(), isNull);
  });
}
