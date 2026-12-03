import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/device_info.dart';

void main() {
  AppDeviceInfo native(String os, [String? type]) => AppDeviceInfo.fromNative(
    operatingSystem: os,
    operatingSystemVersion: 'test version',
    data: {'type': type, 'model': 'test model'},
  );

  test('native device type is exposed through mutually exclusive flags', () {
    for (final (os, type, expected) in [
      ('ios', 'mobile', DeviceType.mobile),
      ('ios', 'pad', DeviceType.pad),
      ('android', 'pc', DeviceType.pc),
      ('ios', 'unknown', DeviceType.unknown),
    ]) {
      final info = native(os, type);
      expect(info.type, expected);
      expect(info.isMobile, expected == DeviceType.mobile);
      expect(info.isPad, expected == DeviceType.pad);
      expect(info.isPc, expected == DeviceType.pc);
      expect(info.model, 'test model');
      expect(info.operatingSystem, os);
    }
  });

  test(
    'Android uses the 600 dp smallest-width threshold and keeps PC priority',
    () {
      AppDeviceInfo android(int width, {String? type}) =>
          AppDeviceInfo.fromNative(
            operatingSystem: 'android',
            operatingSystemVersion: 'test',
            data: {'type': type, 'smallestWidthDp': width},
          );

      expect(android(0).isMobile, isTrue);
      expect(android(599).isMobile, isTrue);
      expect(android(600).isPad, isTrue);
      expect(android(840).isPad, isTrue);
      expect(android(840, type: 'pc').isPc, isTrue);
    },
  );

  test('Android defaults to mobile when the device type is unavailable', () {
    expect(native('android').isMobile, isTrue);
    expect(native('android', 'unknown').isMobile, isTrue);
    expect(
      AppDeviceInfo.fromNative(
        operatingSystem: 'android',
        operatingSystemVersion: 'test',
      ).isMobile,
      isTrue,
    );
  });

  test('device information can be shared and overridden through Riverpod', () {
    final info = native('ios', 'pad');
    final container = ProviderContainer(
      overrides: [deviceInfoProvider.overrideWithValue(info)],
    );
    addTearDown(container.dispose);
    expect(container.read(deviceInfoProvider), same(info));
    expect(container.read(deviceInfoProvider).isPad, isTrue);
  });
}
