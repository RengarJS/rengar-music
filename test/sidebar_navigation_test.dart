import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/home.dart';

void main() {
  testWidgets('侧栏选中胶囊滑动时同步折叠，收起后仍对齐图标', (tester) async {
    final theme = AppThemeController();
    addTearDown(theme.dispose);
    Future<void> show(int index, double extension) => tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: MusicSidebarNavigation(
            selectedIndex: index,
            onDestinationSelected: (_) {},
            themeController: theme,
            onSearch: () {},
            onSettings: () {},
            extended: extension == 80,
            width: 56 + extension * 1.1,
            indicatorExtension: extension,
          ),
        ),
      ),
    );
    Rect indicator() =>
        tester.getRect(find.byKey(const ValueKey('sidebar_indicator')));
    await show(0, 80);
    final start = indicator();
    expect(start.width, 136);
    await show(2, 80);
    await tester.pump(kThemeAnimationDuration ~/ 2);
    await show(2, 40);
    expect(indicator().width, 96);
    expect(indicator().top, closeTo(start.top + 48, 1));
    await show(2, 0);
    await tester.pumpAndSettle();
    expect(indicator().width, 56);
    expect(
      indicator().center,
      tester.getCenter(find.byIcon(SolarIconsBold.userRounded)),
    );
    await show(1, 0);
    await tester.pumpAndSettle();
    expect(
      indicator().center,
      tester.getCenter(find.byIcon(SolarIconsBold.playlistMinimalistic2)),
    );
  });
}
