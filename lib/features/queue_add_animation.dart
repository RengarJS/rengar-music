import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/widgets/skeleton_pulse.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';

enum SongFlightDestination { queue, playback }

const songFlightDuration = Duration(milliseconds: 620);

/// Marks a visible player control as the destination for a song.
class PlaybackAnimationTarget extends StatefulWidget {
  const PlaybackAnimationTarget({
    super.key,
    required this.music,
    required this.child,
    this.destination = SongFlightDestination.queue,
  });

  final MusicController music;
  final Widget child;
  final SongFlightDestination destination;

  @override
  State<PlaybackAnimationTarget> createState() =>
      _PlaybackAnimationTargetState();
}

class _PlaybackAnimationTargetState extends State<PlaybackAnimationTarget> {
  static final _targets =
      <MusicController, Set<_PlaybackAnimationTargetState>>{};

  void _register() => _targets.putIfAbsent(widget.music, () => {}).add(this);

  void _unregister(MusicController music) {
    final targets = _targets[music];
    targets?.remove(this);
    if (targets != null && targets.isEmpty) _targets.remove(music);
  }

  @override
  void initState() {
    super.initState();
    _register();
  }

  @override
  void didUpdateWidget(PlaybackAnimationTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.music != widget.music) {
      _unregister(oldWidget.music);
      _register();
    }
  }

  @override
  void dispose() {
    _unregister(widget.music);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Captures the row position before insertion and animates after the player
/// has rebuilt, including when the queue was previously empty.
void animateSongToPlayer(
  BuildContext context,
  MusicController music,
  Song song, {
  SongFlightDestination destination = SongFlightDestination.queue,
}) {
  if (MediaQuery.disableAnimationsOf(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final row = context.findRenderObject();
  final overlayBox = overlay?.context.findRenderObject();
  if (overlay == null ||
      row is! RenderBox ||
      overlayBox is! RenderBox ||
      !row.hasSize ||
      !overlayBox.hasSize) {
    return;
  }
  final origin = row.localToGlobal(
    Offset(math.min(26, row.size.width / 2), row.size.height / 2),
    ancestor: overlayBox,
  );
  final scheme = Theme.of(context).colorScheme;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted || !overlay.mounted) return;
    final targets = _PlaybackAnimationTargetState._targets[music];
    if (targets == null) return;
    for (final target in targets.toList().reversed) {
      if (!target.mounted ||
          target.widget.destination != destination ||
          ModalRoute.of(target.context)?.isCurrent == false) {
        continue;
      }
      final box = target.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final targetPosition = box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: overlayBox,
      );
      late final OverlayEntry entry;
      entry = OverlayEntry(
        builder: (_) => _QueueFlight(
          origin: origin,
          destination: targetPosition,
          scheme: scheme,
          song: song,
          onComplete: () {
            entry.remove();
            entry.dispose();
          },
        ),
      );
      overlay.insert(entry);
      break;
    }
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}

class _QueueFlight extends StatelessWidget {
  const _QueueFlight({
    required this.origin,
    required this.destination,
    required this.scheme,
    required this.song,
    required this.onComplete,
  });

  final Offset origin;
  final Offset destination;
  final ColorScheme scheme;
  final Song song;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: songFlightDuration,
      curve: Curves.easeInOutCubic,
      onEnd: onComplete,
      builder: (context, progress, _) {
        final position =
            Offset.lerp(origin, destination, progress)! +
            Offset(0, -math.sin(progress * math.pi) * 40);
        return Stack(
          children: [
            Positioned(
              left: position.dx - 18,
              top: position.dy - 18,
              child: Opacity(
                opacity: (1 - ((progress - .8) / .2).clamp(0.0, 1.0)),
                child: Transform.scale(
                  scale: ui.lerpDouble(1, .55, progress)!,
                  child: Material(
                    key: const ValueKey('queue_add_flight'),
                    color: scheme.primaryContainer,
                    elevation: 4,
                    borderRadius: BorderRadius.circular(9),
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: song.cover == null || song.cover!.isEmpty
                          ? null
                          : Image(
                              frameBuilder: artworkFrame,
                              image: artworkImageProvider(song.cover!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.expand(),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
