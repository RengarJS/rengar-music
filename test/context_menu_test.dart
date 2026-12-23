import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/features/context_menu.dart';

void main() {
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
