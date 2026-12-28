import 'package:rengar_music/core/desktop_navigation.dart';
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

AppBar? musicAppBar(
  BuildContext context, {
  required String title,
  MusicAppBarStyle style = MusicAppBarStyle.standard,
}) {
  if (style != MusicAppBarStyle.section &&
      DesktopNavigation.useWindowTitle(context, title)) {
    return null;
  }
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

/// A pinned glass navigation bar for scrolling pages.
class GlassSliverAppBar extends StatelessWidget {
  const GlassSliverAppBar({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    if (DesktopNavigation.useWindowTitle(context, title)) {
      return SliverToBoxAdapter(
        child: SizedBox(height: MediaQuery.paddingOf(context).top),
      );
    }
    return SliverAppBar(
      leading: _appBarBackButton(context),
      pinned: true,
      title: Text(title),
      centerTitle: true,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      forceMaterialTransparency: true,
      systemOverlayStyle: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      flexibleSpace: const AppGlass(radius: 0, child: SizedBox.expand()),
    );
  }
}
