import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LyricsSizePreference {
  static const key = 'lyrics_font_size';
  static const defaultSize = 24;
  static const minSize = 16;
  static const maxSize = 40;
  static final changes = ValueNotifier<int>(0);
  static Future<void> _pendingWrite = Future.value();

  static bool valid(String value) {
    final size = int.tryParse(value);
    return size != null && size >= minSize && size <= maxSize && size.isEven;
  }

  static Future<int> load() async {
    final value = (await SharedPreferences.getInstance()).getString(key);
    return value != null && valid(value) ? int.parse(value) : defaultSize;
  }

  static Future<void> waitForPendingWrites() =>
      _pendingWrite.catchError((Object _) {});

  static Future<void> save(int size) {
    if (!valid('$size')) throw ArgumentError.value(size, 'size');
    final write = _pendingWrite.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(key, '$size')) {
        throw StateError('保存歌词大小失败');
      }
    });
    _pendingWrite = write;
    return write;
  }
}
