import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';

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
class MusicSongItem extends StatefulWidget {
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

  @override
  State<MusicSongItem> createState() => _MusicSongItemState();
}

class _MusicSongItemState extends State<MusicSongItem> {
  bool hovering = false;
  bool menuOpen = false;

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
              for (final action in widget.actions)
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
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => hovering = true),
    onExit: (_) => setState(() => hovering = false),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      enableFeedback: false,
      onTap: widget.onTap,
      onDoubleTap: widget.onDoubleTap,
      onLongPress: widget.actions.isEmpty ? null : () => _showActions(context),
      onSecondaryTapDown: widget.actions.isEmpty
          ? null
          : (details) => _showPointerMenu(context, details.globalPosition),
      child: Row(
        children: [
          Expanded(child: widget.child),
          if ((hovering || menuOpen) && widget.actions.isNotEmpty)
            PopupMenuButton<SongItemAction>(
              tooltip: '歌曲操作',
              icon: const Icon(Icons.more_horiz_rounded),
              onOpened: () => setState(() => menuOpen = true),
              onCanceled: () => setState(() => menuOpen = false),
              onSelected: (action) {
                setState(() => menuOpen = false);
                action.onSelected();
              },
              itemBuilder: (_) => _menuItems(),
            ),
        ],
      ),
    ),
  );

  List<PopupMenuEntry<SongItemAction>> _menuItems() => [
    for (final action in widget.actions)
      PopupMenuItem(
        value: action,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(action.icon),
            const SizedBox(width: 12),
            Text(action.label),
          ],
        ),
      ),
  ];

  Future<void> _showPointerMenu(BuildContext context, Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final localPosition = overlay.globalToLocal(position);
    final selected = await showMenu<SongItemAction>(
      context: context,
      position: RelativeRect.fromRect(
        localPosition & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: _menuItems(),
    );
    if (context.mounted) selected?.onSelected();
  }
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
