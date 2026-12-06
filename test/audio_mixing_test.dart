import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('默认允许混音，设置保存后重新加载并应用', () async {
    SharedPreferences.setMockInitialValues({});
    final applied = <(bool, bool)>[];
    final controller = AudioMixingController(
      apply: (enabled, playing) async => applied.add((enabled, playing)),
    );
    await controller.load();
    expect(controller.enabled, isTrue);
    await controller.select(false, playing: true);
    expect(controller.enabled, isFalse);
    final restored = AudioMixingController(
      apply: (enabled, playing) async => applied.add((enabled, playing)),
    );
    await restored.load();
    expect(restored.enabled, isFalse);
    expect(applied, [(true, false), (false, true), (false, false)]);
    controller.dispose();
    restored.dispose();
  });

  test('iOS 混音保留后台播放类别，关闭时恢复普通播放配置', () {
    final mixed = AudioMixingController.configuration(true);
    final exclusive = AudioMixingController.configuration(false);
    expect(mixed.avAudioSessionCategory, AVAudioSessionCategory.playback);
    expect(
      mixed.avAudioSessionCategoryOptions,
      AVAudioSessionCategoryOptions.mixWithOthers,
    );
    expect(exclusive.avAudioSessionCategory, AVAudioSessionCategory.playback);
    expect(
      exclusive.avAudioSessionCategoryOptions,
      AVAudioSessionCategoryOptions.none,
    );
  });

  test('混音时跳过焦点请求，关闭后请求焦点', () async {
    SharedPreferences.setMockInitialValues({});
    var requests = 0;
    final controller = AudioMixingController(
      apply: (_, _) async {},
      acquireFocus: () async {
        requests++;
        return false;
      },
    );
    await controller.load();
    expect(await controller.preparePlayback(), isTrue);
    await controller.select(false);
    expect(await controller.preparePlayback(), isFalse);
    expect(requests, 1);
    controller.dispose();
  });
}
