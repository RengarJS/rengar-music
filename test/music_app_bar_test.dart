import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/music_app_bar.dart';

void main() {
  testWidgets('桌面返回按钮缩小高亮并保留边缘点击', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: BackTooltipPolicy(
          hideTooltip: true,
          child: MaterialApp(
            initialRoute: '/detail',
            routes: {
              '/': (_) => const SizedBox(),
              '/detail': (context) =>
                  Scaffold(appBar: musicAppBar(context, title: '详情')),
            },
          ),
        ),
      ),
    );
    final back = find.byType(BackButton);
    final ink = find.descendant(of: back, matching: find.byType(InkWell));
    expect(tester.getSize(ink), const Size.square(36));
    expect(tester.getSize(back), const Size.square(48));
    await tester.tapAt(tester.getCenter(back) + const Offset(22, 0));
    await tester.pumpAndSettle();
    expect(find.text('详情'), findsNothing);
  });
}
