import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DuoMode {
  static const key = 'iphone_duo_mode';
  static final enabled = ValueNotifier(false);

  static Future<void> load() async {
    enabled.value =
        (await SharedPreferences.getInstance()).getString(key) == 'enabled';
  }

  static Future<void> save(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, value ? 'enabled' : 'disabled')) {
      throw StateError('保存 iPhone Duo 模式失败');
    }
    enabled.value = value;
  }
}
