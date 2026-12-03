import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/startup_screen.dart';

void main() {
  testWidgets('启动图标和加载条在不同屏幕上居中', (tester) async {
    for (final size in [const Size(320, 568), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: StartupScreen()));
      await tester.pump();

      final icon = tester.getRect(find.byType(Image));
      final progress = tester.getRect(find.byType(LinearProgressIndicator));
      expect(icon.center.dx, size.width / 2);
      expect(progress.center.dx, size.width / 2);
      expect((icon.top + progress.bottom) / 2, size.height / 2);
      expect(progress.top, greaterThan(icon.bottom));
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
