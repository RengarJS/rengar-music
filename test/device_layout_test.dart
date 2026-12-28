import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/device_layout.dart';

void main() {
  for (final type in DeviceType.values) {
    test('global layout and defaults on ${type.name}', () {
      expect(DeviceLayout.resolve(true, type), PageLayout.standard);
      expect(DeviceLayout.resolve(false, type), PageLayout.none);
      expect(
        DeviceLayout.resolve(const DeviceLayout(), type),
        PageLayout.standard,
      );
    });
    test('named layouts on ', () {
      expect(DeviceLayout.resolve('navbar', type), PageLayout.navbar);
      expect(DeviceLayout.resolve('default', type), PageLayout.standard);
      expect(
        DeviceLayout.resolve(
          const DeviceLayout(pc: 'navbar', mobile: false),
          type,
        ),
        type == DeviceType.pc
            ? PageLayout.navbar
            : type == DeviceType.mobile
            ? PageLayout.none
            : PageLayout.standard,
      );
    });
    test('device overrides are independent on ${type.name}', () {
      expect(
        DeviceLayout.resolve(const DeviceLayout(mobile: false), type),
        type == DeviceType.mobile ? PageLayout.none : PageLayout.standard,
      );
      expect(
        DeviceLayout.resolve(const DeviceLayout(pad: false), type),
        type == DeviceType.pad ? PageLayout.none : PageLayout.standard,
      );
      expect(
        DeviceLayout.resolve(const DeviceLayout(pc: false), type),
        type == DeviceType.pc ? PageLayout.none : PageLayout.standard,
      );
      expect(
        DeviceLayout.resolve(
          const DeviceLayout(mobile: false, pc: false),
          type,
        ),
        type == DeviceType.pad || type == DeviceType.unknown
            ? PageLayout.standard
            : PageLayout.none,
      );
    });
  }
  test('reject unsupported layout values', () {
    expect(
      () => DeviceLayout.resolve('false', DeviceType.mobile),
      throwsArgumentError,
    );
  });
}
