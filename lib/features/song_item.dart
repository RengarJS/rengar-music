import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// An action offered when a song item is long pressed.
class SongItemAction {
  const SongItemAction({
    required this.label,
    required this.icon,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final VoidCallback onSelected;
}

/// Presents a song row and delegates its gestures and menu actions to its owner.
class MusicSongItem extends StatelessWidget {
  const MusicSongItem({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.actions = const [],
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final List<SongItemAction> actions;

  Future<void> _showActions(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final selected = await showModalBottomSheet<SongItemAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in actions)
                ListTile(
                  leading: Icon(action.icon),
                  title: Text(action.label),
                  onTap: () => Navigator.pop(sheetContext, action),
                ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted) selected?.onSelected();
  }

  @override
  Widget build(BuildContext context) => InkWell(
    enableFeedback: false,
    onTap: onTap,
    onDoubleTap: onDoubleTap,
    onLongPress: actions.isEmpty ? null : () => _showActions(context),
    child: child,
  );
}
