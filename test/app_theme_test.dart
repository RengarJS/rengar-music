import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';

double contrast(Color a, Color b) {
  final aLuminance = a.computeLuminance();
  final bLuminance = b.computeLuminance();
  final lighter = aLuminance > bLuminance ? aLuminance : bLuminance;
  final darker = aLuminance > bLuminance ? bLuminance : aLuminance;
  return (lighter + .05) / (darker + .05);
}

void main() {
  test('overlay colors follow every theme and keep text readable', () {
    for (final brightness in Brightness.values) {
      final colors = <Color>{};
      for (final color in AppThemeColor.values) {
        final theme = buildAppTheme(color, brightness);
        final overlay = theme.dialogTheme.backgroundColor!;
        colors.add(overlay);
        expect(theme.bottomSheetTheme.modalBackgroundColor, overlay);
        expect(theme.popupMenuTheme.color, overlay);
        expect(overlay, isNot(Colors.white));
        expect(overlay, isNot(Colors.black));
        expect(
          contrast(overlay, theme.colorScheme.onSurface),
          greaterThan(4.5),
        );
        expect(
          contrast(overlay, theme.colorScheme.onSurfaceVariant),
          greaterThan(4.5),
        );
        expect(contrast(overlay, theme.colorScheme.primary), greaterThan(4.5));
        expect(
          overlay.computeLuminance(),
          brightness == Brightness.light ? greaterThan(.5) : lessThan(.15),
        );
      }
      expect(colors.length, AppThemeColor.values.length);
    }
  });

  testWidgets('dialogs and sheets render with the themed background', (
    tester,
  ) async {
    final theme = buildAppTheme(AppThemeColor.rose, Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(title: Text('Dialog')),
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
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
      theme.bottomSheetTheme.modalBackgroundColor,
    );
    await tester.tap(find.text('Sheet'));
    await tester.pumpAndSettle();
    final dialogMaterial = tester.widgetList<Material>(
      find.descendant(of: find.byType(Dialog), matching: find.byType(Material)),
    );
    expect(
      dialogMaterial.any(
        (material) => material.color == theme.dialogTheme.backgroundColor,
      ),
      isTrue,
    );
  });
}
