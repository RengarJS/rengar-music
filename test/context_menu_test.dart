import 'package:rengar_music/core/bubble_menu.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/features/context_menu.dart';

void main() {
  for (final top in [20.0, 520.0]) {
    testWidgets('bubble points to button at y=$top', (tester) async {
      int? selected;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    top: top,
                    right: 8,
                    child: BubbleMenuButton<int>(
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 1, child: Text('option')),
                      ],
                      onSelected: (value) => selected = value,
                      child: const SizedBox.square(
                        dimension: 48,
                        child: Text('open'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final button = tester.getRect(find.byType(BubbleMenuButton<int>));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final bubble = find.byWidgetPredicate(
        (w) => w is PhysicalShape && w.clipper is BubbleClipper,
      );
      final rect = tester.getRect(bubble);
      final path = tester
          .widget<PhysicalShape>(bubble)
          .clipper
          .getClip(rect.size);
      final up = top > 300;
      expect(up ? button.top - rect.bottom : rect.top - button.bottom, 4);
      expect(
        path.contains(
          Offset(button.center.dx - rect.left, up ? rect.height - 1 : 1),
        ),
        isTrue,
      );
      await tester.tap(find.text('option'));
      await tester.pumpAndSettle();
      expect(selected, 1);
    });
  }
  for (final x in [550.0, 568.0, 569.0, 790.0]) {
    testWidgets('desktop menu at x=$x', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              const AppDeviceInfo(
                type: DeviceType.pc,
                operatingSystem: 'windows',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: Text('target'))),
        ),
      );
      showContextMenu<int>(
        context: tester.element(find.text('target')),
        globalPosition: Offset(x, 100),
        items: const [PopupMenuItem(value: 1, child: Text('action'))],
      );
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(PopupMenuItem<int>));
      expect(x <= 568 ? rect.left : rect.right, x);
    });
  }
}
