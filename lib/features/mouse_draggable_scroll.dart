import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

/// Allows mouse dragging while preserving the inherited scrolling behavior.
class MouseDraggableScroll extends StatelessWidget {
  const MouseDraggableScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: child,
    );
  }
}
