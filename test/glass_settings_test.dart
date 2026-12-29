import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/glass_settings.dart';

void main() {
  test('slider midpoint preserves default optics', () {
    expect(
      GlassSettings.fromIntensity(50).encode(),
      const GlassSettings().encode(),
    );
  });

  test('tint and blur increase without losing the clear glass edge', () {
    var previous = GlassSettings.fromIntensity(0);
    expect(previous[GlassParameter.refraction], greaterThan(100));
    expect(previous[GlassParameter.light], greaterThan(0));
    for (var i = 1; i <= 100; i++) {
      final next = GlassSettings.fromIntensity(i);
      expect(
        next[GlassParameter.transparency],
        lessThanOrEqualTo(previous[GlassParameter.transparency]),
      );
      expect(
        next[GlassParameter.blur],
        greaterThanOrEqualTo(previous[GlassParameter.blur]),
      );
      previous = next;
    }
  });

  test('all slider positions survive backup and restore', () {
    for (var i = 0; i <= 100; i++) {
      final settings = GlassSettings.fromIntensity(i);
      final restored = GlassSettings.decode(settings.encode());
      expect(restored.intensity, i);
      expect(restored.encode(), settings.encode());
    }
  });
}
