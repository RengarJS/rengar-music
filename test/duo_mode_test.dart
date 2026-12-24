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
    expect(DuoMode.style.value, PlayerStyle.classic);
    await DuoMode.save(PlayerStyle.duo);
    DuoMode.style.value = PlayerStyle.classic;
    await DuoMode.load();
    expect(DuoMode.style.value, PlayerStyle.duo);
    await DuoMode.save(PlayerStyle.flow);
    final backup = DataBackup(MusicStorage());
    final exported = await backup.export();
    await DuoMode.save(PlayerStyle.classic);
    await backup.restore(backup.parse(exported));
    expect(DuoMode.style.value, PlayerStyle.flow);
    final raw = jsonDecode(exported) as Map;
    raw['data'][DuoMode.key] = 'bad';
    expect(() => backup.parse(jsonEncode(raw)), throwsFormatException);
    raw['data'].remove(DuoMode.key);
    await backup.restore(backup.parse(jsonEncode(raw)));
    expect(DuoMode.style.value, PlayerStyle.classic);
  });
}
