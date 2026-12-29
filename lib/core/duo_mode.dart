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

typedef PlayerButtons = ({bool enabled, int seconds});

class DuoMode {
  static const buttonsKey = 'player_buttons';
  static const delays = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 30];
  static const defaults = (enabled: true, seconds: 5);
  static final buttons = ValueNotifier<PlayerButtons>(defaults);

  static PlayerButtons decodeButtons(String? raw) {
    if (raw == null) return defaults;
    final parts = raw.split(':');
    if (parts.length == 2) {
      final enabled = bool.tryParse(parts.first);
      final seconds = int.tryParse(parts.last);
      if (enabled != null && seconds != null && delays.contains(seconds)) {
        return (enabled: enabled, seconds: seconds);
      }
    }
    throw const FormatException();
  }

  static Future<void> saveButtons(PlayerButtons value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      buttonsKey,
      '${value.enabled}:${value.seconds}',
    )) {
      throw StateError('保存播放按钮设置失败');
    }
    buttons.value = value;
  }

  static const key = 'iphone_duo_mode';
  static final style = ValueNotifier(PlayerStyle.classic);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    style.value = PlayerStyle.decode(prefs.getString(key));
    try {
      buttons.value = decodeButtons(prefs.getString(buttonsKey));
    } on FormatException {
      buttons.value = defaults;
    }
  }

  static Future<void> save(PlayerStyle value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, value.code)) {
      throw StateError('保存播放页样式失败');
    }
    style.value = value;
  }
}
