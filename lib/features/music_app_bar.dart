import 'package:rengar_music/core/app_glass.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Controls whether the standard back button displays its tooltip.
class BackTooltipPolicy extends InheritedWidget {
  const BackTooltipPolicy({
    super.key,
    required this.hideTooltip,
    required super.child,
  });

  final bool hideTooltip;

  @override
  bool updateShouldNotify(BackTooltipPolicy oldWidget) =>
      hideTooltip != oldWidget.hideTooltip;
}

/// Leaves the app bar's normal leading behavior intact when no back button is
/// needed, including for full-screen dialogs.
Widget? _appBarBackButton(BuildContext context) {
  final policy = context
      .dependOnInheritedWidgetOfExactType<BackTooltipPolicy>();
  final route = ModalRoute.of(context);
  if (policy?.hideTooltip != true ||
      route?.impliesAppBarDismissal != true ||
      (route is PageRoute && route.fullscreenDialog)) {
    return null;
  }
  return Semantics(
    key: const ValueKey('desktop_back_button'),
    label: MaterialLocalizations.of(context).backButtonTooltip,
    button: true,
    onTap: () => Navigator.maybePop(context),
    child: const ExcludeSemantics(
      child: TooltipVisibility(
        visible: false,
        child: Center(
          child: BackButton(
            style: ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size.zero),
              fixedSize: WidgetStatePropertyAll(Size.square(36)),
              padding: WidgetStatePropertyAll(EdgeInsets.zero),
              tapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.standard,
            ),
          ),
        ),
      ),
    ),
  );
}

enum MusicAppBarStyle { standard, splitSettings, section }

AppBar musicAppBar(
  BuildContext context, {
  required String title,
  MusicAppBarStyle style = MusicAppBarStyle.standard,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  if (style == MusicAppBarStyle.section) {
    return AppBar(
      title: Text(title),
      centerTitle: false,
      titleSpacing: 24,
      toolbarHeight: 44,
      titleTextStyle: theme.textTheme.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: colors.onSurfaceVariant,
      ),
      backgroundColor: colors.surfaceContainerLow,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
    );
  }
  final splitSettings = style == MusicAppBarStyle.splitSettings;
  return AppBar(
    title: Text(title),
    leading: _appBarBackButton(context),
    backgroundColor: Colors.transparent,
    flexibleSpace: AppGlass(
      radius: 0,
      tint: splitSettings ? colors.surfaceContainerLow : colors.surface,
      child: const SizedBox.expand(),
    ),
    scrolledUnderElevation: splitSettings ? 0 : null,
    titleTextStyle: splitSettings
        ? theme.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          )
        : null,
  );
}

/// A pinned navigation bar whose title moves and shrinks as its sliver scrolls.
/// Place it first in a [CustomScrollView] that extends into the top safe area.
class CollapsingTitleAppBar extends StatelessWidget {
  const CollapsingTitleAppBar({
    super.key,
    required this.title,
    this.compact = false,
  });

  final String title;
  final bool compact;

  @override
  Widget build(BuildContext context) => SliverAppBar(
    leading: _appBarBackButton(context),
    pinned: true,
    expandedHeight: compact ? null : 120,
    title: compact ? Text(title) : null,
    centerTitle: compact ? true : null,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    forceMaterialTransparency: true,
    systemOverlayStyle: Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    flexibleSpace: compact
        ? const AppGlass(radius: 0, child: SizedBox.expand())
        : LayoutBuilder(
            builder: (context, constraints) {
              final topPadding = MediaQuery.paddingOf(context).top;
              final progress =
                  ((120 + topPadding - constraints.maxHeight) /
                          (120 - kToolbarHeight))
                      .clamp(0.0, 1.0);
              return ClipRect(
                child: AppGlass(
                  radius: 0,
                  child: ClipRect(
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
                              maxWidth:
                                  (constraints.maxWidth - 48 - 64 * progress)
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
