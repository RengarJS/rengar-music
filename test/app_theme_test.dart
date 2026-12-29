import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void _expectNeutralGray(Color color) {
  final argb = color.toARGB32();
  final r = (argb >> 16) & 0xff;
  final g = (argb >> 8) & 0xff;
  final b = argb & 0xff;
  expect(r, g);
  expect(g, b);
}

void main() {
  test('浅色与暗黑模式下背景色均保持中性，不跟随主题色变化', () {
    for (final brightness in Brightness.values) {
      final baseline = buildAppTheme(AppThemeColor.values.first, brightness);
      final primaries = <Color>{};

      for (final color in AppThemeColor.values) {
        final theme = buildAppTheme(color, brightness);
        final scheme = theme.colorScheme;
        expect(theme.cardTheme.color, scheme.surfaceContainerLow);
        expect(
          scheme.surfaceContainerLow.computeLuminance(),
          greaterThan(theme.scaffoldBackgroundColor.computeLuminance()),
        );
        if (brightness == Brightness.light) {
          expect(theme.cardTheme.color, Colors.white);
        }
        expect(theme.hoverColor, Colors.transparent);
        final overlayColor = theme.iconButtonTheme.style!.overlayColor!;
        expect(overlayColor.resolve({WidgetState.hovered}), theme.hoverColor);
        expect(
          overlayColor.resolve({WidgetState.hovered, WidgetState.pressed}),
          isNull,
        );
        primaries.add(scheme.primary);

        final surfaces = [
          theme.scaffoldBackgroundColor,
          theme.navigationBarTheme.backgroundColor!,
          theme.dialogTheme.backgroundColor!,
          theme.bottomSheetTheme.backgroundColor!,
          theme.bottomSheetTheme.modalBackgroundColor!,
          theme.popupMenuTheme.color!,
          scheme.surface,
          scheme.surfaceDim,
          scheme.surfaceBright,
          scheme.surfaceContainerLowest,
          scheme.surfaceContainerLow,
          scheme.surfaceContainer,
          scheme.surfaceContainerHigh,
          scheme.surfaceContainerHighest,
        ];
        final baselineSurfaces = [
          baseline.scaffoldBackgroundColor,
          baseline.navigationBarTheme.backgroundColor!,
          baseline.dialogTheme.backgroundColor!,
          baseline.bottomSheetTheme.backgroundColor!,
          baseline.bottomSheetTheme.modalBackgroundColor!,
          baseline.popupMenuTheme.color!,
          baseline.colorScheme.surface,
          baseline.colorScheme.surfaceDim,
          baseline.colorScheme.surfaceBright,
          baseline.colorScheme.surfaceContainerLowest,
          baseline.colorScheme.surfaceContainerLow,
          baseline.colorScheme.surfaceContainer,
          baseline.colorScheme.surfaceContainerHigh,
          baseline.colorScheme.surfaceContainerHighest,
        ];

        expect(surfaces, baselineSurfaces);
        for (final surface in surfaces) {
          _expectNeutralGray(surface);
        }
        expect(scheme.surfaceTint, Colors.transparent);

        final overlay = theme.dialogTheme.backgroundColor!;
        expect(theme.bottomSheetTheme.backgroundColor, overlay);
        expect(theme.bottomSheetTheme.modalBackgroundColor, overlay);
        expect(theme.popupMenuTheme.color, overlay);

        for (final surface in [
          scheme.surface,
          scheme.surfaceContainerLow,
          scheme.surfaceContainerHigh,
          overlay,
        ]) {
          expect(_contrast(surface, scheme.onSurface), greaterThan(4.5));
          expect(_contrast(surface, scheme.onSurfaceVariant), greaterThan(4.5));
        }

        if (brightness == Brightness.dark) {
          expect(scheme.surface.computeLuminance(), lessThan(.05));
          expect(
            overlay.computeLuminance(),
            greaterThan(scheme.surface.computeLuminance()),
          );
          expect(overlay.computeLuminance(), lessThan(.1));
        } else {
          expect(scheme.surface.computeLuminance(), greaterThan(.9));
          expect(overlay, Colors.white);
        }
      }

      expect(primaries.length, AppThemeColor.values.length);
    }
    expect(
      identical(
        buildAppTheme(AppThemeColor.lavender, Brightness.light),
        buildAppTheme(AppThemeColor.lavender, Brightness.light),
      ),
      isTrue,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name} 模式下页面与浮层均使用不随主题色变化的中性背景', (tester) async {
      final lavender = buildAppTheme(AppThemeColor.lavender, brightness);
      final coral = buildAppTheme(AppThemeColor.coral, brightness);

      Future<({Color? scaffold, Color? sheet, Color? dialog})> measure(
        ThemeData theme,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: theme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (context) => TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            const AlertDialog(title: Text('Dialog')),
                      ),
                      child: const Text('Sheet'),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        final scaffoldColor = tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byType(Scaffold),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color;
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final sheetColor = tester
            .widget<BottomSheet>(find.byType(BottomSheet))
            .backgroundColor;
        await tester.tap(find.text('Sheet'));
        await tester.pumpAndSettle();
        final dialogColor = tester
            .widgetList<Material>(
              find.descendant(
                of: find.byType(Dialog),
                matching: find.byType(Material),
              ),
            )
            .map((material) => material.color)
            .firstWhere((color) => color == theme.dialogTheme.backgroundColor);
        return (
          scaffold: scaffoldColor,
          sheet: sheetColor,
          dialog: dialogColor,
        );
      }

      final first = await measure(lavender);
      final second = await measure(coral);
      expect(first.scaffold, lavender.colorScheme.surface);
      expect(second.scaffold, first.scaffold);
      expect(first.sheet, lavender.bottomSheetTheme.modalBackgroundColor);
      expect(second.sheet, first.sheet);
      expect(first.dialog, lavender.dialogTheme.backgroundColor);
      expect(second.dialog, first.dialog);
    });
  }
}
