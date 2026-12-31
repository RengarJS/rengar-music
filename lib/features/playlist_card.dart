import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/music.dart';

/// A playlist preview whose cover shares a transition with its destination.
class PlaylistCard extends StatelessWidget {
  const PlaylistCard({
    super.key,
    required this.playlist,
    required this.heroTag,
    required this.cover,
    required this.onTap,
    this.width,
    this.titleMaxLines = 2,
    this.titleHeight = 1.25,
    this.coverSpacing = 9,
    this.subtitleSpacing = 4,
    this.showEmptySubtitle = false,
    this.borderRadius = 16,
    this.subtitle,
    this.coverBadge,
  });

  final PlaylistEntry playlist;
  final Object heroTag;
  final Widget cover;
  final VoidCallback onTap;
  final double? width;
  final int titleMaxLines;
  final double? titleHeight;
  final double coverSpacing, subtitleSpacing, borderRadius;
  final bool showEmptySubtitle;
  final String? subtitle;
  final Widget? coverBadge;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: GlassCard(
      radius: borderRadius,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        borderRadius: BorderRadius.circular(borderRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PlaylistCoverHero(tag: heroTag, child: cover),
                    if (coverBadge != null)
                      Positioned(top: 6, right: 6, child: coverBadge!),
                  ],
                ),
              ),
              SizedBox(height: coverSpacing),
              Text(
                playlist.title,
                maxLines: titleMaxLines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  height: titleHeight,
                ),
              ),
              if ((subtitle ?? playlist.subtitle).isNotEmpty ||
                  showEmptySubtitle)
                Padding(
                  padding: EdgeInsets.only(top: subtitleSpacing),
                  child: Text(
                    subtitle ?? playlist.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class PlaylistCoverHero extends StatelessWidget {
  const PlaylistCoverHero({super.key, required this.tag, required this.child});

  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Hero(tag: tag, transitionOnUserGestures: true, child: child);
}
