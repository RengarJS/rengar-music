import 'package:rengar_music/core/device_info.dart';

enum PageLayout { standard, navbar, none }

/// Each device accepts true/default, false, or navbar.
class DeviceLayout {
  const DeviceLayout({this.mobile = true, this.pad = true, this.pc = true});

  final Object mobile;
  final Object pad;
  final Object pc;

  static PageLayout resolve(Object layout, DeviceType type) {
    final value = layout is DeviceLayout
        ? switch (type) {
            DeviceType.mobile => layout.mobile,
            DeviceType.pad => layout.pad,
            DeviceType.pc => layout.pc,
            DeviceType.unknown => true,
          }
        : layout;
    return switch (value) {
      true || 'default' => PageLayout.standard,
      false => PageLayout.none,
      'navbar' => PageLayout.navbar,
      PageLayout kind => kind,
      _ => throw ArgumentError.value(
        value,
        'layout',
        'Expected bool, default or navbar',
      ),
    };
  }
}
