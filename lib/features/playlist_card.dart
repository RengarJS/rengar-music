import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/music.dart';

/// Borderless floating full-bleed record sleeve card for playlists across
/// Discover, Search, and Collected Playlists.
class PlaylistCard extends StatefulWidget {
  const PlaylistCard({
    super.key,
    required this.playlist,
    required this.heroTag,
    required this.cover,
    required this.onTap,
    this.width,
    this.titleMaxLines = 2,
    this.titleHeight = 1.28,
    this.coverSpacing = 9,
    this.subtitleSpacing = 3,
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
  State<PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<PlaylistCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final sub = widget.subtitle ?? widget.playlist.subtitle;
    final radius = BorderRadius.circular(widget.borderRadius);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);

    return SizedBox(
      width: widget.width,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  transform: Matrix4.translationValues(
                    0,
                    _hovered ? -3 : 0,
                    0,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: silk.isDark
                              ? (_hovered ? 0.56 : 0.40)
                              : (_hovered ? 0.16 : 0.10),
                        ),
                        blurRadius: _hovered ? 22 : 14,
                        spreadRadius: -4,
                        offset: Offset(0, _hovered ? 10 : 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PlaylistCoverHero(
                          tag: widget.heroTag,
                          child: widget.cover,
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: radius,
                                border: Border.all(
                                  color: silk.isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.black.withValues(alpha: 0.06),
                                  width: 0.75,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.coverBadge != null)
                          Positioned(
                            top: 7,
                            right: 7,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.44),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  width: 0.6,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: widget.coverBadge!,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(height: widget.coverSpacing),
              Text(
                widget.playlist.title,
                maxLines: widget.titleMaxLines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  height: widget.titleHeight,
                  color: _hovered ? silk.accentText : silk.label,
                ),
              ),
              if (sub.isNotEmpty || widget.showEmptySubtitle)
                Padding(
                  padding: EdgeInsets.only(top: widget.subtitleSpacing),
                  child: Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: silk.label2,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PlaylistCoverHero extends StatelessWidget {
  const PlaylistCoverHero({super.key, required this.tag, required this.child});

  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Hero(tag: tag, transitionOnUserGestures: true, child: child);
}
