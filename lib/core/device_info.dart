import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DeviceType { mobile, pad, pc, unknown }

/// Device information captured at startup.
class AppDeviceInfo {
  const AppDeviceInfo({
    required this.type,
    required this.operatingSystem,
    required this.operatingSystemVersion,
    this.model,
    this.isSimulator = false,
  });

  final DeviceType type;
  final String operatingSystem;
  final String operatingSystemVersion;
  final String? model;
  final bool isSimulator;

  bool get isMobile => type == DeviceType.mobile;
  bool get isPad => type == DeviceType.pad;
  bool get isPc => type == DeviceType.pc;

  static const _channel = MethodChannel('rengar_music/device_info');

  /// Called once during startup. Mobile platforms provide native form factors.
  static Future<AppDeviceInfo> load() async {
    final os = Platform.operatingSystem;
    final version = Platform.operatingSystemVersion;
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      return AppDeviceInfo(
        type: DeviceType.pc,
        operatingSystem: os,
        operatingSystemVersion: version,
      );
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final data = await _channel.invokeMapMethod<String, dynamic>('getInfo');
        return fromNative(
          operatingSystem: os,
          operatingSystemVersion: version,
          data: data,
        );
      } on PlatformException {
        // Keep startup usable if native device information is unavailable.
      } on MissingPluginException {
        // This can also occur in widget tests without a native host.
      }
    }
    return fromNative(operatingSystem: os, operatingSystemVersion: version);
  }

  /// Android uses 600 dp as the tablet threshold and defaults to phone.
  static AppDeviceInfo fromNative({
    required String operatingSystem,
    required String operatingSystemVersion,
    Map<String, dynamic>? data,
  }) {
    final width = data?['smallestWidthDp'];
    final type = switch (data?['type']) {
      'pc' => DeviceType.pc,
      _ when operatingSystem == 'android' && width is num && width >= 600 =>
        DeviceType.pad,
      _ when operatingSystem == 'android' => DeviceType.mobile,
      'mobile' => DeviceType.mobile,
      'pad' => DeviceType.pad,
      _ => DeviceType.unknown,
    };
    return AppDeviceInfo(
      type: type,
      operatingSystem: operatingSystem,
      operatingSystemVersion: operatingSystemVersion,
      model: data?['model'] as String?,
      isSimulator: data?['isSimulator'] == true,
    );
  }
}

/// Shared throughout the app; initialized before the main UI is displayed.
final deviceInfoProvider = Provider<AppDeviceInfo>(
  (ref) => AppDeviceInfo.fromNative(
    operatingSystem: Platform.operatingSystem,
    operatingSystemVersion: Platform.operatingSystemVersion,
    data: Platform.isMacOS || Platform.isWindows || Platform.isLinux
        ? {'type': 'pc'}
        : null,
  ),
);
