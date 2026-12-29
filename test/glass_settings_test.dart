import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/features/glass_settings_page.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GlassSettings.current.value = const GlassSettings();
  });
  test('启动读取旧模糊值，修改后优先加载全局设置', () async {
    SharedPreferences.setMockInitialValues({GlassSettings.legacyKey: '12'});
    final prefs = await SharedPreferences.getInstance();
    GlassSettings.load(prefs);
    expect(GlassSettings.current.value[GlassParameter.blur], 12);
    GlassSettings.current.value = const GlassSettings(enabled: false);
    await GlassSettings.save();
    GlassSettings.load(prefs);
    expect(GlassSettings.current.value.enabled, isFalse);
    expect(GlassSettings.current.value[GlassParameter.blur], 3);
  });

  test('全局玻璃设置支持旧值、备份和范围校验', () async {
    final backup = DataBackup(MusicStorage());
    GlassSettings.current.value = const GlassSettings(
      enabled: false,
      values: {GlassParameter.blur: 0, GlassParameter.light: 90},
    );
    await GlassSettings.save();
    final exported = await backup.export();
    GlassSettings.current.value = const GlassSettings();
    await backup.restore(backup.parse(exported));
    expect(GlassSettings.current.value.enabled, false);
    expect(GlassSettings.current.value[GlassParameter.light], 90);
    final old = jsonDecode(exported) as Map;
    (old['data'] as Map).remove(GlassSettings.key);
    old['data'][GlassSettings.legacyKey] = '17';
    await backup.restore(backup.parse(jsonEncode(old)));
    expect(GlassSettings.current.value[GlassParameter.blur], 17);
    old['data'][GlassSettings.legacyKey] = '21';
    expect(() => backup.parse(jsonEncode(old)), throwsFormatException);
    for (final p in GlassParameter.values) {
      expect(
        () => GlassSettings.decode(
          jsonEncode({'enabled': true, p.name: p.max + 1}),
        ),
        throwsFormatException,
      );
    }
  });
  testWidgets('窄屏调整、关闭、重置同步到其他玻璃区域', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AppGlass(child: SizedBox(width: 80, height: 40)),
                Expanded(child: GlassSettingsPage()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(GlassParameter.blur)));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<glass.AdaptiveGlass>(find.byType(glass.AdaptiveGlass).first)
          .settings
          .blur,
      10,
    );
    await tester.tap(find.text('启用液态玻璃'));
    await tester.pumpAndSettle();
    expect(find.byType(glass.AdaptiveGlass), findsNothing);
    await tester.scrollUntilVisible(find.text('恢复默认'), 150);
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(GlassSettings.current.value[GlassParameter.blur], 3);
    expect(find.byType(glass.AdaptiveGlass), findsWidgets);
  });
}
