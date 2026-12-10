import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/lyrics_size_preference.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('歌词大小可持久化并随备份导出和恢复，兼容旧备份', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await LyricsSizePreference.load(), 24);
    await LyricsSizePreference.save(32);
    expect(await LyricsSizePreference.load(), 32);
    final backup = DataBackup(MusicStorage());
    final exported = await backup.export();
    final data = backup.parse(exported);
    expect(data[LyricsSizePreference.key], '32');
    final legacy = jsonDecode(exported) as Map<String, dynamic>;
    (legacy['data'] as Map).remove(LyricsSizePreference.key);
    expect(
      backup.parse(jsonEncode(legacy)),
      isNot(contains(LyricsSizePreference.key)),
    );
    (legacy['data'] as Map)[LyricsSizePreference.key] = '42';
    expect(() => backup.parse(jsonEncode(legacy)), throwsFormatException);
    await LyricsSizePreference.save(20);
    final revision = LyricsSizePreference.changes.value;
    await backup.restore(data);
    expect(await LyricsSizePreference.load(), 32);
    expect(LyricsSizePreference.changes.value, revision + 1);
  });
}
