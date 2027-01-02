import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/mobile_pickers.dart';
import 'package:rengar_music/features/sheet_header.dart';
import 'package:rengar_music/core/settings_icon.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/context_menu.dart';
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
  final VoidCallback? onSelected;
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
    if (isMobileDevice(context) && availableActions.length <= 4) {
      final selected = await showMobileActionSheet<SongItemAction>(
        context: context,
        actions: [
          for (final action in availableActions)
            if (action.onSelected != null)
              MobileActionSheetItem<SongItemAction>(
                value: action,
                label: action.label,
                icon: action.icon,
                destructive: action.label.contains('删除') ||
                    action.label.contains('移除'),
              ),
        ],
      );
      if (context.mounted) selected?.onSelected?.call();
      return;
    }
    final selected = await showModalBottomSheet<SongItemAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (sheetContext) => SheetBody(
        heightFactor: null,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, action) in availableActions.indexed) ...[
                if (index > 0)
                  const Padding(
                    padding: EdgeInsets.only(left: 64, right: 16),
                    child: Divider(height: 0.5, thickness: 0.5),
                  ),
                AppListRow(
                  enabled: action.onSelected != null,
                  leading: SettingsIconBadge(
                    icon: action.icon,
                    size: 34,
                    iconSize: 18,
                    radius: 9,
                  ),
                  title: Text(action.label),
                  onTap: () => Navigator.pop(sheetContext, action),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (context.mounted) selected?.onSelected?.call();
  }

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final availableActions = actionsBuilder?.call(context) ?? actions;
    if (availableActions.isEmpty) return;
    final selected = await showContextMenu<SongItemAction>(
      context: context,
      globalPosition: position,
      items: [
        for (final action in availableActions)
          PopupMenuItem(
            enabled: action.onSelected != null,
            value: action,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(action.icon, size: 20),
                const SizedBox(width: 16),
                Text(action.label),
              ],
            ),
          ),
      ],
    );
    if (context.mounted) selected?.onSelected?.call();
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
    this.showPlatform = true,
    this.selected = false,
  });

  final Song song;
  final bool showAlbum;
  final bool showPlatform;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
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
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  letterSpacing: -0.1,
                  color: selected ? silk.accentText : silk.label,
                ),
              ),
            ),
            if (showPlatform &&
                !song.isLocalAudio &&
                song.source.isNotEmpty) ...[
              const SizedBox(width: 8),
              SongPlatformBadge(id: song.source),
            ],
          ],
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Expanded(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: silk.label2,
                ),
              ),
            ),
            if (duration != null) ...[
              const SizedBox(width: 8),
              Text(
                '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: silk.label2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class SongPlatformBadge extends StatelessWidget {
  const SongPlatformBadge({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final name = PlatformIcon.names[id];
    if (name != null) {
      return Semantics(
        label: name,
        child: PlatformIcon(id: id, size: 16),
      );
    }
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
}
