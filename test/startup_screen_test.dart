import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/startup_screen.dart';

void main() {
  testWidgets('启动页根据主题切换浅色和深色背景', (tester) async {
    Future<void> show(Brightness brightness) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const StartupScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    LinearGradient gradient() {
      final decoration =
          tester
                  .widget<DecoratedBox>(find.byType(DecoratedBox).first)
                  .decoration
              as BoxDecoration;
      return decoration.gradient! as LinearGradient;
    }

    await show(Brightness.light);
    expect(gradient().colors, [
      const Color(0xfffaf9fd),
      const Color(0xffedeefa),
    ]);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .color,
      const Color(0xff7563b8),
    );

    await show(Brightness.dark);
    expect(gradient().colors, [
      const Color(0xff191820),
      const Color(0xff252633),
    ]);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .color,
      const Color(0xffc8bced),
    );
  });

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
