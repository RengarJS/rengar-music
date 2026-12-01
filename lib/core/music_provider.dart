import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/ios_audio_handler.dart';

final musicStorageProvider = Provider<MusicStorage>((ref) => MusicStorage());

/// Allows the app and tests to supply a controller owned by their caller.
final musicControllerOverrideProvider = Provider<MusicController?>(
  (ref) => null,
);

/// Shares the controller and forwards its notifications to Riverpod listeners.
final musicControllerProvider = Provider<MusicController>((ref) {
  final provided = ref.watch(musicControllerOverrideProvider);
  final controller =
      provided ?? MusicController(storage: ref.read(musicStorageProvider));
  if (provided == null) iosAudioHandler?.attach(controller);
  void notify() => ref.notifyListeners();

  controller.addListener(notify);
  ref.onDispose(() {
    controller.removeListener(notify);
    if (provided == null) {
      iosAudioHandler?.detach(controller);
      controller.dispose();
    }
  });
  return controller;
});
