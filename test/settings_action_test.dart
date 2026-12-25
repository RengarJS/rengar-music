import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/features/settings_action.dart';

void main() {
  for (final type in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
    testWidgets('设置按钮宽度适配 ${type.name}', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: '',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                child: SettingsAction(
                  child: FilledButton(
                    onPressed: () {},
                    child: const Text('操作'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(FilledButton)).width,
        type == DeviceType.mobile ? 400 : 280,
      );
    });
  }
}
