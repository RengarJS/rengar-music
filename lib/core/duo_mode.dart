import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PlayerStyle {
  classic('经典', 'disabled'),
  duo('3D', 'enabled'),
  flow('流动', 'flow');

  const PlayerStyle(this.label, this.code);
  final String label;
  final String code;

  static PlayerStyle decode(String? code) =>
      values.firstWhere((item) => item.code == code, orElse: () => classic);
}

class DuoMode {
  static const key = 'iphone_duo_mode';
  static final style = ValueNotifier(PlayerStyle.classic);

  static Future<void> load() async {
    style.value = PlayerStyle.decode(
      (await SharedPreferences.getInstance()).getString(key),
    );
  }

  static Future<void> save(PlayerStyle value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, value.code)) {
      throw StateError('保存播放页样式失败');
    }
    style.value = value;
  }
}
