import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Controls the shared audio session and Android audio focus for music playback.
class AudioMixingController extends ChangeNotifier {
  AudioMixingController({
    Future<void> Function(bool enabled, bool playing)? apply,
    Future<bool> Function()? acquireFocus,
    bool? defaultEnabled,
  }) : _applyOverride = apply,
       _acquireFocusOverride = acquireFocus,
       _defaultEnabled = defaultEnabled ?? !Platform.isIOS,
       enabled = defaultEnabled ?? !Platform.isIOS;

  static const preferenceKey = 'audio_mix_with_others';
  final Future<void> Function(bool enabled, bool playing)? _applyOverride;
  final Future<bool> Function()? _acquireFocusOverride;
  final bool _defaultEnabled;
  bool enabled;
  Future<void> _pending = Future.value();

  static AudioSessionConfiguration configuration(bool enabled) =>
      const AudioSessionConfiguration.music().copyWith(
        avAudioSessionCategoryOptions: enabled
            ? AVAudioSessionCategoryOptions.mixWithOthers
            : AVAudioSessionCategoryOptions.none,
      );

  Future<void> load({bool playing = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(preferenceKey);
    await _update(
      saved == null ? _defaultEnabled : saved != 'disabled',
      playing,
    );
  }

  Future<void> select(bool value, {bool playing = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await _update(value, playing);
    if (!await prefs.setString(preferenceKey, value ? 'enabled' : 'disabled')) {
      throw StateError('保存播放设置失败');
    }
  }

  Future<void> _update(bool value, bool playing) {
    _pending = _pending.catchError((Object _) {}).then((_) async {
      if (_applyOverride != null) {
        await _applyOverride(value, playing);
      } else if (Platform.isIOS || Platform.isAndroid) {
        final session = await AudioSession.instance;
        await session.configure(configuration(value));
        if (Platform.isAndroid) {
          if (value) {
            await session.setActive(false);
          } else if (playing) {
            if (!await session.setActive(true)) {
              throw StateError('无法获取音频焦点');
            }
          }
        }
      }
      enabled = value;
      notifyListeners();
    });
    return _pending;
  }

  Future<bool> preparePlayback() async {
    await _pending;
    if (enabled) return true;
    if (_acquireFocusOverride != null) return _acquireFocusOverride();
    if (!Platform.isAndroid) return true;
    return (await AudioSession.instance).setActive(true);
  }
}

final audioMixing = AudioMixingController();

/// Android must skip the player's automatic focus request in mixing mode.
class MixingAudioPlayer extends AudioPlayer {
  MixingAudioPlayer() : super(handleAudioSessionActivation: false);

  @override
  Future<void> play() async {
    if (await audioMixing.preparePlayback()) await super.play();
  }
}
