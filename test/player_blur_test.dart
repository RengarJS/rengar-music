import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/player_blur.dart';
import 'package:rengar_music/features/player_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('模糊强度支持备份恢复、旧备份及范围校验', () async {
    SharedPreferences.setMockInitialValues({});
    final backup = DataBackup(MusicStorage());
    await PlayerBlur.save(0);
    final exported = await backup.export();
    await PlayerBlur.save(20);
    await backup.restore(backup.parse(exported));
    expect(PlayerBlur.value.value, 0);
    final old = jsonDecode(exported) as Map;
    (old['data'] as Map).remove(PlayerBlur.key);
    await backup.restore(backup.parse(jsonEncode(old)));
    expect(PlayerBlur.value.value, 3);
    old['data'][PlayerBlur.key] = '21';
    expect(() => backup.parse(jsonEncode(old)), throwsFormatException);
  });

  testWidgets('窄屏预览模糊强度并重置', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = choosePlayerBlur(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(tester.widget<PlayerGlass>(find.byType(PlayerGlass)).blur, 10);
    expect(PlayerBlur.value.value, 3);
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(await result, 3);
  });
}
