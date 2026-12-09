import 'dart:io';

import 'package:flutter/services.dart';

/// Gives iOS time to resolve and start a track after the previous one stops.
class IosPlaybackTask {
  const IosPlaybackTask({this.enabled, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('rengar_music/playback_task');

  final bool? enabled;
  final MethodChannel _channel;

  Future<T> run<T>(Future<T> Function() operation) async {
    if (!(enabled ?? Platform.isIOS)) return operation();
    int? task;
    try {
      task = await _channel.invokeMethod<int>('begin');
    } on PlatformException {
      // Playback must remain usable if iOS cannot grant background time.
    } on MissingPluginException {
      // The native bridge may not exist in tests or an older app build.
    }
    try {
      return await operation();
    } finally {
      if (task != null) {
        try {
          await _channel.invokeMethod<void>('end', task);
        } on PlatformException {
          // The native expiration handler also releases the task.
        } on MissingPluginException {
          // Playback completion must not depend on the bridge.
        }
      }
    }
  }
}

const iosPlaybackTask = IosPlaybackTask();
