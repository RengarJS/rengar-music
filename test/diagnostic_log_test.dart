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

  test('keeps the newest 100 entries and trims existing files', () async {
    final directory = await Directory.systemTemp.createTemp('rengar-log-count');
    addTearDown(() => directory.delete(recursive: true));
    final log = DiagnosticLog(directory: () async => directory);
    for (var i = 0; i < 105; i++) {
      log.record('播放错误', 'entry-$i-end');
    }
    var saved = await log.read();
    expect(RegExp(r'^\[\d{4}-', multiLine: true).allMatches(saved).length, 100);
    expect(saved, isNot(contains('entry-4-end')));
    expect(saved, contains('entry-5-end'));
    expect(saved, contains('entry-104-end'));

    final file = File('${directory.path}/diagnostic.log');
    await file.writeAsString(
      List.generate(
        102,
        (i) => '[2026-12-09T08:00:00.000] 错误\nold-$i-end\n\n',
      ).join(),
    );
    saved = await log.read();
    expect(saved, isNot(contains('old-1-end')));
    expect(saved, contains('old-2-end'));
    expect(saved, contains('old-101-end'));
    expect(await file.readAsString(), saved);
  });
}
