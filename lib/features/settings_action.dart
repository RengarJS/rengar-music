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
