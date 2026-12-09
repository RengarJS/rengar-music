import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/diagnostic_log.dart';

void main() {
  test('persists, redacts, bounds and clears diagnostics in order', () async {
    final directory = await Directory.systemTemp.createTemp('rengar-log-test');
    addTearDown(() => directory.delete(recursive: true));
    final log = DiagnosticLog(directory: () async => directory);
    log.record(
      '播放',
      '请求失败 https://example.com/audio?token=abc',
      context: '歌曲: 测试',
    );
    log.record('错误', 'token=secret');
    final saved = await log.read();
    expect(saved, contains('歌曲: 测试'));
    expect(saved, contains('[网址已隐藏]'));
    expect(saved, isNot(contains('secret')));
    expect(saved.indexOf('播放'), lessThan(saved.indexOf('错误')));
    for (var i = 0; i < 30; i++) {
      log.record('错误', 'x' * 10000);
    }
    expect(
      (await log.read()).length,
      lessThanOrEqualTo(DiagnosticLog.maxCharacters),
    );
    await log.clear();
    expect(await log.read(), isEmpty);
  });
}
