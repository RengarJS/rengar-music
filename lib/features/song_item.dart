import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_add_animation.dart';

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
class MusicSongItem extends ConsumerStatefulWidget {
  const MusicSongItem({
    super.key,
    required this.child,
    this.onTap,
    this.tapIdentity,
    this.actions = const [],
    this.actionsBuilder,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Identifies the song when a list reuses this row for another item.
  final Object? tapIdentity;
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
  ConsumerState<MusicSongItem> createState() => _MusicSongItemState();
}

class _MusicSongItemState extends ConsumerState<MusicSongItem> {
  Timer? _tapCooldown;

  @override
  void didUpdateWidget(covariant MusicSongItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tapIdentity != widget.tapIdentity) {
      _tapCooldown?.cancel();
      _tapCooldown = null;
    }
  }

  @override
  void dispose() {
    _tapCooldown?.cancel();
    super.dispose();
  }

  void _onTap() {
    if (_tapCooldown != null) return;
    // Keep repeated taps from starting another flight while one is visible.
    _tapCooldown = Timer(songFlightDuration, () {
      _tapCooldown = null;
    });
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(10),
    enableFeedback: false,
    onTap: widget.onTap == null ? null : _onTap,
    onLongPress:
        ref.watch(deviceInfoProvider).isPc ||
            (widget.actions.isEmpty && widget.actionsBuilder == null)
        ? null
        : () => widget._showActions(context, haptic: true),
    onSecondaryTapUp: widget.actions.isEmpty && widget.actionsBuilder == null
        ? null
        : (details) {
            if (ref.read(deviceInfoProvider).isPc) {
              widget._showContextMenu(context, details.globalPosition);
            } else {
              widget._showActions(context);
            }
          },
    child: widget.child,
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
