import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/app_glass.dart';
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
      ProviderScope(
        child: MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: MusicSidebarNavigation(
              selectedIndex: index,
              onDestinationSelected: (_) {},
              themeController: theme,
              onSettings: () {},
              extended: extension == 80,
              width: 56 + extension * 1.1,
              indicatorExtension: extension,
            ),
          ),
        ),
      ),
    );
    Rect indicator() =>
        tester.getRect(find.byKey(const ValueKey('sidebar_indicator')));
    await show(0, 80);
    expect(find.byIcon(SolarIconsOutline.magnifier), findsNothing);
    expect(find.byTooltip('设置'), findsOneWidget);
    final settings = find.widgetWithIcon(
      InsetGlassIconButton,
      SolarIconsOutline.settings,
    );
    expect(tester.getSize(settings), const Size(56, 48));
    final ink = find.descendant(of: settings, matching: find.byType(InkWell));
    final border = tester.widget<InkWell>(ink).customBorder!;
    final rect = tester.getRect(ink);
    expect(
      border.getOuterPath(rect).getBounds(),
      Rect.fromCircle(center: tester.getCenter(settings), radius: 18),
    );
    final surfaces = tester.widgetList<AppGlass>(find.byType(AppGlass));
    expect(
      surfaces.where((g) => g.capsules!.single.size == const Size.square(36)),
      hasLength(2),
    );
    final glass = tester.widget<AppGlass>(
      find.descendant(
        of: find.byKey(const ValueKey('sidebar_indicator')),
        matching: find.byType(AppGlass),
      ),
    );
    expect(glass.clear, isTrue);
    expect(glass.capsules!.single.size, indicator().size);
    final buttons = find.byType(InsetGlassButton);
    Color? hover(int index) => tester
        .widget<InkWell>(
          find.descendant(
            of: buttons.at(index),
            matching: find.byType(InkWell),
          ),
        )
        .hoverColor;
    expect(hover(0), Colors.transparent);
    expect(
      hover(1),
      Theme.of(tester.element(buttons.first)).colorScheme.primary
          .withValues(alpha: .08),
    );
    final start = indicator();
    expect(start.width, 136);
    await show(2, 80);
    expect(hover(2), Colors.transparent);
    expect(hover(0), hover(1));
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
