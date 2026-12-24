import 'package:rengar_music/core/bubble_menu.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> showContextMenu<T>({
  required BuildContext context,
  required Offset globalPosition,
  required List<PopupMenuEntry<T>> items,
}) {
  return showBubbleMenu<T>(
    context: context,
    globalPosition: globalPosition,
    items: items,
    width: 224,
  );
}
