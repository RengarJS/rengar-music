import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Duo 模式默认关闭，持久化并随备份恢复，兼容旧版', () async {
    SharedPreferences.setMockInitialValues({});
    await DuoMode.load();
    expect(DuoMode.enabled.value, false);
    await DuoMode.save(true);
    DuoMode.enabled.value = false;
    await DuoMode.load();
    expect(DuoMode.enabled.value, true);
    final backup = DataBackup(MusicStorage());
    final exported = await backup.export();
    await DuoMode.save(false);
    await backup.restore(backup.parse(exported));
    expect(DuoMode.enabled.value, true);
    final raw = jsonDecode(exported) as Map;
    raw['data'][DuoMode.key] = 'bad';
    expect(() => backup.parse(jsonEncode(raw)), throwsFormatException);
    raw['data'].remove(DuoMode.key);
    await backup.restore(backup.parse(jsonEncode(raw)));
    expect(DuoMode.enabled.value, false);
  });
}
