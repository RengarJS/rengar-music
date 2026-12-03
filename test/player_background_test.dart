import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/player_background.dart';

void main() {
  testWidgets(
    'updates the gradient from loaded artwork and falls back when removed',
    (tester) async {
      const url = 'https://example.test/player-cover.png';
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 32, 64),
        Paint()..color = const Color(0xffc22d42),
      );
      canvas.drawRect(
        const Rect.fromLTWH(32, 0, 32, 64),
        Paint()..color = const Color(0xff235bc7),
      );
      final picture = recorder.endRecording();
      final image = await tester.runAsync(() => picture.toImage(64, 64));
      picture.dispose();
      final provider = NetworkImage(url);
      final key = await provider.obtainKey(ImageConfiguration.empty);
      PaintingBinding.instance.imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)),
        ),
      );

      Widget player(String? cover) => MaterialApp(
        home: PlayerBackground(coverUrl: cover, child: const Text('歌词')),
      );
      LinearGradient gradient() =>
          (tester
                          .widget<AnimatedContainer>(
                            find.byKey(const ValueKey('player_background')),
                          )
                          .decoration!
                      as BoxDecoration)
                  .gradient!
              as LinearGradient;

      await tester.pumpWidget(player(null));
      final fallback = gradient().colors;
      await tester.pumpWidget(player(url));
      for (
        var i = 0;
        i < 20 && gradient().colors.every((c) => fallback.contains(c));
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      final coverColors = gradient().colors;
      expect(coverColors, isNot(fallback));
      expect(
        coverColors.any(
          (c) =>
              HSLColor.fromColor(c).hue < 30 || HSLColor.fromColor(c).hue > 330,
        ),
        isTrue,
      );
      expect(
        coverColors.any(
          (c) =>
              HSLColor.fromColor(c).hue > 190 &&
              HSLColor.fromColor(c).hue < 260,
        ),
        isTrue,
      );
      await tester.pumpWidget(player(null));
      expect(gradient().colors, fallback);
      PaintingBinding.instance.imageCache.evict(key);
    },
  );

  testWidgets('translucent card uses the same gradient as the player', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: const [
            PlayerBackground(coverUrl: null, child: Text('播放器')),
            PlayerBackground(
              coverUrl: null,
              opacity: .78,
              adaptSystemUi: false,
              child: Text('卡片'),
            ),
          ],
        ),
      ),
    );

    LinearGradient gradientFor(String label) {
      final background = find.ancestor(
        of: find.text(label),
        matching: find.byKey(const ValueKey('player_background')),
      );
      final decoration =
          tester.widget<AnimatedContainer>(background).decoration!
              as BoxDecoration;
      return decoration.gradient! as LinearGradient;
    }

    final player = gradientFor('播放器');
    final card = gradientFor('卡片');
    expect(card.begin, player.begin);
    expect(card.end, player.end);
    expect(card.colors, [
      for (final color in player.colors) color.withValues(alpha: .78),
    ]);
  });

  testWidgets('player overlays follow the gradient in light and dark themes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.teal,
              brightness: brightness,
            ),
          ),
          home: PlayerBackground(
            coverUrl: null,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (sheetContext) => TextButton(
                    onPressed: () => showDialog<void>(
                      context: sheetContext,
                      builder: (_) => const AlertDialog(title: Text('对话框')),
                    ),
                    child: const Text('面板'),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      final playerTheme = Theme.of(tester.element(find.text('打开')));
      final decoration =
          tester
                  .widget<AnimatedContainer>(
                    find.byKey(const ValueKey('player_background')),
                  )
                  .decoration!
              as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      expect(playerTheme.colorScheme.surface, gradient.colors[1]);

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final sheetTheme = Theme.of(tester.element(find.text('面板')));
      expect(
        sheetTheme.bottomSheetTheme.modalBackgroundColor,
        gradient.colors[1],
      );
      expect(sheetTheme.bottomSheetTheme.modalElevation, greaterThan(0));

      await tester.tap(find.text('面板'));
      await tester.pumpAndSettle();
      final dialogTheme = Theme.of(tester.element(find.text('对话框')));
      expect(
        dialogTheme.dialogTheme.backgroundColor,
        playerTheme.colorScheme.surfaceContainer,
      );
      expect(dialogTheme.dialogTheme.elevation, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
    }
  });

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
