import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GlassParameter {
  blur(3, 0, 20),
  transparency(92, 0, 100),
  thickness(16, 1, 40),
  refraction(120, 100, 200),
  light(50, 0, 100);

  const GlassParameter(this.initial, this.min, this.max);
  final int initial, min, max;
}

class GlassSettings {
  const GlassSettings({
    this.enabled = true,
    this.intensity = 50,
    this.values = const {},
  });
  final bool enabled;
  final Map<GlassParameter, int> values;
  int operator [](GlassParameter p) => values[p] ?? p.initial;

  final int intensity;

  factory GlassSettings.fromIntensity(int intensity) {
    assert(intensity >= 0 && intensity <= 100);
    final t = intensity / 100;
    final right = (2 * t - 1).clamp(0.0, 1.0);
    final opacity = 16 * t + 48 * right * right;
    // Keep the glass edge visible even at maximum transparency.
    return GlassSettings(
      intensity: intensity,
      values: {
        GlassParameter.blur: (1 + opacity / 4).round(),
        GlassParameter.transparency: 100 - opacity.round(),
      },
    );
  }
  static const key = 'glass_settings';
  static const legacyKey = 'mini_player_blur';
  static final current = ValueNotifier(const GlassSettings());
  static Future<void> _pending = Future.value();
  static Future<void> wait() => _pending.catchError((Object _) {});

  static GlassSettings decode(String? raw, {String? legacy}) {
    if (raw == null && legacy == null) return const GlassSettings();
    final data = raw == null
        ? {'blur': int.tryParse(legacy!), 'enabled': true}
        : jsonDecode(raw);
    if (data is! Map || data['enabled'] is! bool) throw const FormatException();
    final values = <GlassParameter, int>{};
    for (final p in GlassParameter.values) {
      if (!data.containsKey(p.name)) continue;
      final n = data[p.name];
      if (n is! int || n < p.min || n > p.max) throw const FormatException();
      values[p] = n;
    }
    final intensity = data.containsKey('intensity')
        ? data['intensity']
        : values[GlassParameter.light] ?? 50;
    if (intensity is! int || intensity < 0 || intensity > 100) {
      throw const FormatException();
    }
    return GlassSettings(
      enabled: data['enabled'],
      intensity: intensity,
      values: values,
    );
  }

  static void load(SharedPreferences prefs) {
    try {
      current.value = decode(
        prefs.getString(key),
        legacy: prefs.getString(legacyKey),
      );
    } on FormatException {
      current.value = const GlassSettings();
    }
  }

  String encode() => jsonEncode({
    'enabled': enabled,
    'intensity': intensity,
    for (final p in GlassParameter.values) p.name: this[p],
  });

  static Future<void> save() {
    final settings = current.value;
    return _pending = wait().then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(key, settings.encode())) {
        throw StateError('保存液态玻璃设置失败');
      }
    });
  }
}
