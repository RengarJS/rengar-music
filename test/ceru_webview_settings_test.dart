import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

void main() {
  test('Android 音源运行时不清除其他 WebView 的 Cookie', () {
    final settings = ceruWebViewSettings(TargetPlatform.android);
    expect(settings.incognito, isFalse);
    expect(settings.cacheEnabled, isFalse);
    expect(settings.domStorageEnabled, isFalse);
  });

  test('其他目标平台使用无痕模式', () {
    for (final platform in [
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      expect(ceruWebViewSettings(platform).incognito, isTrue);
    }
  });
}
