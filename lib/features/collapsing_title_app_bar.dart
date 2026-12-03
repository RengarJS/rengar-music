import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/app_bar_back_button.dart';

/// A pinned navigation bar whose title moves and shrinks as its sliver scrolls.
/// Place it first in a [CustomScrollView] that extends into the top safe area.
class CollapsingTitleAppBar extends StatelessWidget {
  const CollapsingTitleAppBar({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => SliverAppBar(
    leading: appBarBackButton(context),
    pinned: true,
    expandedHeight: 120,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    forceMaterialTransparency: true,
    systemOverlayStyle: Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    flexibleSpace: LayoutBuilder(
      builder: (context, constraints) {
        final topPadding = MediaQuery.paddingOf(context).top;
        final progress =
            ((120 + topPadding - constraints.maxHeight) /
                    (120 - kToolbarHeight))
                .clamp(0.0, 1.0);
        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface
                  .withValues(alpha: .72),
              child: Padding(
                padding: EdgeInsets.only(
                  top: topPadding,
                  left: 24 * (1 - progress),
                ),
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
                        maxWidth: (constraints.maxWidth - 48 - 64 * progress)
                            .clamp(0.0, double.infinity),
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
              ),
            ),
          ),
        );
      },
    ),
  );
}
