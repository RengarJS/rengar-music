import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';

Future<T?> showContextMenu<T>({
  required BuildContext context,
  required Offset globalPosition,
  required List<PopupMenuEntry<T>> items,
}) {
  final isPc = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(deviceInfoProvider).isPc;
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
  final anchor = overlay.globalToLocal(globalPosition);
  const width = 224.0;
  const margin = 8.0; // material_ui popup menu screen padding.
  return showMenu<T>(
    context: context,
    constraints: isPc ? const BoxConstraints.tightFor(width: width) : null,
    positionBuilder: (context, constraints) {
      final bounds = Offset.zero & constraints.biggest;
      if (!isPc) {
        return RelativeRect.fromRect(Rect.fromPoints(anchor, anchor), bounds);
      }
      final right = bounds.right - MediaQuery.paddingOf(context).right - margin;
      final left = anchor.dx + width <= right ? anchor.dx : anchor.dx - width;
      // Anchor both edges so either alignment chosen by showMenu lands here.
      return RelativeRect.fromRect(
        Rect.fromLTWH(left, anchor.dy, width, 0),
        bounds,
      );
    },
    items: items,
  );
}
