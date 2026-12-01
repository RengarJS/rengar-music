import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/player_background.dart';

void main() {
  testWidgets(
    'uses theme colors when the cover is missing and follows theme changes',
    (tester) async {
      Widget player(Color seed, Brightness brightness) => MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: seed,
            brightness: brightness,
          ),
        ),
        home: const PlayerBackground(coverUrl: null, child: Text('歌词')),
      );

      await tester.pumpWidget(player(Colors.blue, Brightness.light));
      final finder = find.byKey(const ValueKey('player_background'));
      final light =
          tester.widget<AnimatedContainer>(finder).decoration! as BoxDecoration;
      final lightColors = (light.gradient! as LinearGradient).colors;
      expect(lightColors.toSet().length, greaterThan(1));
      final lightText = Theme.of(tester.element(find.text('歌词')))
          .colorScheme
          .onSurface;
      expect(
        (lightColors.first.computeLuminance() + .05) /
            (lightText.computeLuminance() + .05),
        greaterThan(4.5),
      );

      await tester.pumpWidget(player(Colors.deepOrange, Brightness.dark));
      await tester.pumpAndSettle();
      final dark =
          tester.widget<AnimatedContainer>(finder).decoration! as BoxDecoration;
      final darkColors = (dark.gradient! as LinearGradient).colors;
      final darkText = Theme.of(tester.element(find.text('歌词')))
          .colorScheme
          .onSurface;
      expect(darkColors, isNot(lightColors));
      expect(
        (darkText.computeLuminance() + .05) /
            (darkColors.first.computeLuminance() + .05),
        greaterThan(4.5),
      );
    },
  );
}
