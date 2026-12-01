import 'package:material_ui/material_ui.dart';

/// A pinned navigation bar whose title moves and shrinks as its sliver scrolls.
/// Place it first in a [CustomScrollView] inside a top [SafeArea].
class CollapsingTitleAppBar extends StatelessWidget {
  const CollapsingTitleAppBar({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => SliverAppBar(
    primary: false,
    pinned: true,
    expandedHeight: 120,
    flexibleSpace: LayoutBuilder(
      builder: (context, constraints) {
        final progress =
            ((120 - constraints.maxHeight) / (120 - kToolbarHeight)).clamp(
              0.0,
              1.0,
            );
        return Padding(
          padding: EdgeInsets.only(left: 24 * (1 - progress)),
          child: Align(
            alignment: Alignment.lerp(
              Alignment.bottomLeft,
              Alignment.center,
              progress,
            )!,
            child: Padding(
              padding: EdgeInsets.only(bottom: 12 * (1 - progress)),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (constraints.maxWidth - 48 - 64 * progress).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 30 - 10 * progress,
                    fontWeight: FontWeight.lerp(
                      FontWeight.w800,
                      FontWeight.w500,
                      progress,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
