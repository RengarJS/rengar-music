import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PlayerBlur {
  static const key = 'mini_player_blur';
  static const initial = 3;
  static const max = 20;
  static final value = ValueNotifier(initial);

  static int? parse(String? raw) {
    final n = int.tryParse(raw ?? '');
    return n != null && n >= 0 && n <= max ? n : null;
  }

  static Future<void> save(int blur) async {
    RangeError.checkValueInInterval(blur, 0, max);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, '$blur')) {
      throw StateError('保存模糊强度失败');
    }
    value.value = blur;
  }
}
