import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecordIconPreference {
  static const key = 'record_platform_icon';
  static final changes = ValueNotifier<int>(0);

  static Future<bool> load() async =>
      (await SharedPreferences.getInstance()).getString(key) != 'hidden';

  static Future<void> save(bool visible) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, visible ? 'visible' : 'hidden');
    changes.value++;
  }
}
