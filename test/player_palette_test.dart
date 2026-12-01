import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_palette.dart';

void main() {
  test(
    'groups similar shades and keeps prominent contrasting cover colors',
    () {
      final pixels = <int>[];
      void add(int r, int g, int b, int count, [int alpha = 255]) {
        for (var i = 0; i < count; i++) {
          pixels.addAll([r, g, b, alpha]);
        }
      }

      // Red spans several quantization bins but represents one large region.
      add(195, 35, 45, 400);
      add(210, 40, 50, 300);
      add(30, 80, 195, 250);
      add(230, 185, 40, 150);
      add(0, 255, 0, 500, 0); // Transparent pixels must not affect the palette.
      final colors = extractPlayerPalette(Uint8List.fromList(pixels));
      expect(colors, hasLength(3));
      expect(colors.first.r, greaterThan(.7));
      expect(colors.first.g, lessThan(.25));
      expect(colors.any((c) => c.b > .65 && c.r < .2), isTrue);
      expect(colors.any((c) => c.r > .75 && c.g > .6 && c.b < .3), isTrue);
    },
  );

  test(
    'preserves cover hues and keeps text and accent readable in both modes',
    () {
      const palette = [Color(0xffbf2440), Color(0xff2256ca), Color(0xffdbb926)];
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return (math.max(x, y) + .05) / (math.min(x, y) + .05);
      }

      for (final dark in [false, true]) {
        final text = dark ? const Color(0xffd4cfd6) : const Color(0xff51484f);
        final foreground = dark
            ? const Color(0xfff8f7fa)
            : const Color(0xff201b20);
        final colors = playerGradientColors(
          palette,
          dark: dark,
          textColor: text,
        );
        final accent = playerReadableAccent(
          dark ? Colors.yellow : Colors.brown,
          colors,
          foreground,
        );
        for (var i = 0; i < colors.length; i++) {
          expect(contrast(colors[i], text), greaterThanOrEqualTo(4.5));
          expect(contrast(colors[i], accent), greaterThanOrEqualTo(4.5));
          final inputHue = HSLColor.fromColor(palette[i]).hue;
          final outputHue = HSLColor.fromColor(colors[i]).hue;
          expect((inputHue - outputHue).abs(), lessThan(2));
        }
        expect(colors.toSet(), hasLength(3));
      }
    },
  );

  test('ignores an entirely transparent cover', () {
    expect(extractPlayerPalette(Uint8List.fromList([255, 0, 0, 0])), isEmpty);
  });
}
