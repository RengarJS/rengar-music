import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('默认值按平台生效，iOS 默认使用非混播音频会话', () async {
    for (final defaultEnabled in [false, true]) {
      final applied = <bool>[];
      final controller = AudioMixingController(
        defaultEnabled: defaultEnabled,
        apply: (enabled, _) async => applied.add(enabled),
      );
      await controller.load();
      expect(controller.enabled, defaultEnabled);
      expect(applied, [defaultEnabled]);
      controller.dispose();
    }
    expect(
      AudioMixingController.configuration(false).avAudioSessionCategoryOptions,
      AVAudioSessionCategoryOptions.none,
    );
    expect(
      AudioMixingController.configuration(true).avAudioSessionCategoryOptions,
      AVAudioSessionCategoryOptions.mixWithOthers,
    );
  });

  test('保存和恢复用户主动选择的混播设置', () async {
    final controller = AudioMixingController(
      defaultEnabled: false,
      apply: (_, _) async {},
    );
    await controller.select(true);
    final restored = AudioMixingController(
      defaultEnabled: false,
      apply: (_, _) async {},
    );
    await restored.load();
    expect(restored.enabled, isTrue);

    await restored.select(false);
    await controller.load();
    expect(controller.enabled, isFalse);
    controller.dispose();
    restored.dispose();
  });
}
