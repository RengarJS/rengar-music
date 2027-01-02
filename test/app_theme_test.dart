import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('暗色操作文字跟随正文色，浅色保留主题色', () {
    for (final color in AppThemeColor.values) {
      for (final brightness in Brightness.values) {
        final theme = buildAppTheme(color, brightness);
        final scheme = theme.colorScheme;
        final expected = brightness == Brightness.dark
            ? scheme.onSurface
            : scheme.primary;
        expect(scheme.actionForeground, expected);
        final foreground = theme.textButtonTheme.style?.foregroundColor;
        expect(foreground?.resolve({}) ?? scheme.primary, expected);
        expect(foreground?.resolve({WidgetState.disabled}), isNull);
      }
    }
  });

  test('theme colors have the requested labels and seeds', () {
    expect(AppThemeColor.values.map((color) => (color.label, color.seed)), [
      ('春叶绿', const Color(0xff6fba2c)),
      ('洒蓝', const Color(0xff182876)),
      ('胭脂红', const Color(0xff9d1f2f)),
      ('星灰绿', const Color(0xff003d37)),
      ('火星橙', const Color(0xffeb6127)),
      ('晶石紫', const Color(0xff690dad)),
      ('枫叶橙', const Color(0xfff6ab00)),
      ('霓虹粉', const Color(0xffea6097)),
    ]);
  });

  test('saved colors, old colors and unknown values load correctly', () async {
    final savedColors = {
      for (final color in AppThemeColor.values) color.name: color,
      'lavender': AppThemeColor.crystalPurple,
      'ocean': AppThemeColor.blue,
      'mint': AppThemeColor.springGreen,
      'coral': AppThemeColor.marsOrange,
      'rose': AppThemeColor.neonPink,
      'amber': AppThemeColor.mapleOrange,
      'unknown': AppThemeColor.crystalPurple,
    };
    SharedPreferences.setMockInitialValues({});
    final defaultController = AppThemeController();
    expect(defaultController.color, AppThemeColor.crystalPurple);
    await defaultController.load();
    expect(defaultController.color, AppThemeColor.crystalPurple);
    defaultController.dispose();
    for (final entry in savedColors.entries) {
      SharedPreferences.setMockInitialValues({
        AppThemeController.preferenceKey: entry.key,
      });
      final controller = AppThemeController();
      await controller.load();
      expect(controller.color, entry.value, reason: entry.key);
      controller.dispose();
    }
  });

  test('selected color survives a reload', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppThemeController();
    await controller.select(AppThemeColor.rouge);
    final restored = AppThemeController();
    await restored.load();
    expect(restored.color, AppThemeColor.rouge);
    controller.dispose();
    restored.dispose();
  });

  test('ambient page wash uses opaque blended mist with subtle alpha', () {
    for (final color in AppThemeColor.values) {
      for (final brightness in Brightness.values) {
        final silk = AppSilkColors.resolve(color, brightness);
        expect(silk.ambientWashColor.a, 1.0);
        expect(
          silk.ambientWashColor,
          Color.alphaBlend(silk.accentMist, silk.bg),
        );
        expect(
          silk.accentMist.a,
          lessThanOrEqualTo(brightness == Brightness.dark ? 0.14 : 0.08),
          reason: '$color ($brightness)',
        );
      }
    }
  });
}
