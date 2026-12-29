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
    expect(DuoMode.buttons.value, (enabled: true, seconds: 5));
    const custom = (enabled: false, seconds: 8);
    await DuoMode.saveButtons(custom);
    DuoMode.buttons.value = DuoMode.defaults;
    await DuoMode.load();
    expect(DuoMode.buttons.value, custom);
    final backup = DataBackup(MusicStorage());
    final exported = await backup.export();
    await DuoMode.save(PlayerStyle.classic);
    await DuoMode.saveButtons(DuoMode.defaults);
    await backup.restore(backup.parse(exported));
    expect(DuoMode.buttons.value, custom);
    expect(DuoMode.style.value, PlayerStyle.flow);
    final raw = jsonDecode(exported) as Map;
    raw['data'][DuoMode.key] = 'bad';
    expect(() => backup.parse(jsonEncode(raw)), throwsFormatException);
    raw['data'].remove(DuoMode.key);
    raw['data'][DuoMode.buttonsKey] = 'true:0';
    expect(() => backup.parse(jsonEncode(raw)), throwsFormatException);
    raw['data'].remove(DuoMode.buttonsKey);
    await backup.restore(backup.parse(jsonEncode(raw)));
    expect(DuoMode.buttons.value, DuoMode.defaults);
    expect(DuoMode.style.value, PlayerStyle.classic);
  });
}
