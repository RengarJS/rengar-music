import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';

/// An action offered by a song item.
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
class MusicSongItem extends ConsumerWidget {
  const MusicSongItem({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.actions = const [],
    this.actionsBuilder,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final List<SongItemAction> actions;
  final List<SongItemAction> Function(BuildContext context)? actionsBuilder;

  Future<void> _showActions(BuildContext context, {bool haptic = false}) async {
    final availableActions = actionsBuilder?.call(context) ?? actions;
    if (availableActions.isEmpty) return;
    if (haptic) HapticFeedback.mediumImpact();
    final selected = await showModalBottomSheet<SongItemAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in availableActions)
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

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final availableActions = actionsBuilder?.call(context) ?? actions;
    if (availableActions.isEmpty) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final anchor = overlay.globalToLocal(position);
    final selected = await showMenu<SongItemAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(anchor, anchor),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final action in availableActions)
          PopupMenuItem(
            value: action,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(action.icon),
                const SizedBox(width: 16),
                Text(action.label),
              ],
            ),
          ),
      ],
    );
    if (context.mounted) selected?.onSelected();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => InkWell(
    borderRadius: BorderRadius.circular(10),
    enableFeedback: false,
    onTap: onTap,
    onDoubleTap: onDoubleTap,
    onLongPress: actions.isEmpty && actionsBuilder == null
        ? null
        : () => _showActions(context, haptic: true),
    onSecondaryTapUp: actions.isEmpty && actionsBuilder == null
        ? null
        : (details) {
            if (ref.read(deviceInfoProvider).isPc) {
              _showContextMenu(context, details.globalPosition);
            } else {
              _showActions(context);
            }
          },
    child: child,
  );
}

/// Song title and platform share the first line; artist and duration the second.
class SongDetails extends StatelessWidget {
  const SongDetails({
    super.key,
    required this.song,
    this.showAlbum = false,
    this.selected = false,
  });

  final Song song;
  final bool showAlbum;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = [
      song.artist,
      if (showAlbum) song.album,
    ].where((value) => value.isNotEmpty).join(' · ');
    final duration = song.duration;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: selected ? theme.colorScheme.primary : null,
                ),
              ),
            ),
            if (song.source.isNotEmpty) ...[
              const SizedBox(width: 8),
              SongPlatformBadge(id: song.source),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (duration != null) ...[
              const SizedBox(width: 8),
              Text(
                '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Shows known platform artwork and preserves unknown provider IDs as text.
class SongPlatformBadge extends StatelessWidget {
  const SongPlatformBadge({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    const names = {
      'tx': 'QQ音乐',
      'wy': '网易云音乐',
      'kg': '酷狗音乐',
      'kw': '酷我音乐',
      'mg': '咪咕音乐',
      'qs': '汽水音乐',
    };
    final name = names[id];
    if (name == null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 72),
        child: Text(
          id,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    }
    return Semantics(
      label: name,
      child: PlatformIcon(id: id, size: 16),
    );
  }
}
