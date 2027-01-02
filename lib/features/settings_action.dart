import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';

class SettingsAction extends ConsumerWidget {
  const SettingsAction({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceInfoProvider);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: device.isPad || device.isPc ? 280 : double.infinity,
        ),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// Whether settings are shown in the pad/pc split view (right pane) rather
/// than mobile push pages.
bool settingsIsWide(BuildContext context) {
  try {
    final device = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(deviceInfoProvider);
    return device.isPad || device.isPc;
  } catch (_) {
    return false;
  }
}

/// Content padding for settings sub-pages matching the H5 layout: the split
/// pane already supplies outer margins, mobile pages use 16 dp gutters.
EdgeInsets settingsPagePadding(BuildContext context) => settingsIsWide(context)
    ? const EdgeInsets.fromLTRB(4, 0, 4, 28)
    : const EdgeInsets.fromLTRB(16, 12, 16, 36);
