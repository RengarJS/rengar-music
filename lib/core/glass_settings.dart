import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GlassParameter {
  blur('模糊强度', 3, 0, 20),
  transparency('背景透明度', 92, 0, 100),
  thickness('玻璃厚度', 16, 1, 40),
  refraction('折射率', 120, 100, 200),
  light('高光强度', 50, 0, 100);

  const GlassParameter(this.label, this.initial, this.min, this.max);
  final String label;
  final int initial, min, max;

  String display(int n) => switch (this) {
    transparency || light => '$n%',
    refraction => (n / 100).toStringAsFixed(2),
    _ => '$n',
  };
}

class GlassSettings {
  const GlassSettings({this.enabled = true, this.values = const {}});
  final bool enabled;
  final Map<GlassParameter, int> values;
  int operator [](GlassParameter p) => values[p] ?? p.initial;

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
    return GlassSettings(enabled: data['enabled'], values: values);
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
