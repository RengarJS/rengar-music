import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/desktop_navigation.dart';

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
  if (route?.impliesAppBarDismissal != true) return null;
  final style = InsetGlassIconButton.style(context, 34);
  if (route is PageRoute && route.fullscreenDialog) {
    return CloseButton(style: style);
  }
  if (policy?.hideTooltip != true) return BackButton(style: style);
  return Semantics(
    key: const ValueKey('desktop_back_button'),
    label: MaterialLocalizations.of(context).backButtonTooltip,
    button: true,
    onTap: () => Navigator.maybePop(context),
    child: ExcludeSemantics(
      child: TooltipVisibility(
        visible: false,
        child: Center(
          child: BackButton(
            style: style.copyWith(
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

AppBar? musicAppBar(BuildContext context, {required String title}) {
  if (DesktopNavigation.useWindowTitle(context, title)) return null;
  final silk = context.silk;
  return AppBar(
    title: Text(
      title,
      style: TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: silk.label,
      ),
    ),
    leading: _appBarBackButton(context),
    centerTitle: true,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    forceMaterialTransparency: true,
    flexibleSpace: AppGlass(
      radius: 0,
      tint: silk.frostBg,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: silk.separator, width: 0.5)),
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

/// Pages with independent scroll controllers (e.g. split settings) keep them.
class ScrollingPageBar extends StatefulWidget {
  const ScrollingPageBar({super.key, required this.bar, required this.child});
  final PreferredSizeWidget bar;
  final Widget child;

  @override
  State<ScrollingPageBar> createState() => _ScrollingPageBarState();
}

class _ScrollingPageBarState extends State<ScrollingPageBar> {
  bool visible = true;

  bool _onScroll(ScrollUpdateNotification event) {
    final metrics = event.metrics;
    final delta = event.scrollDelta ?? 0;
    if (metrics.axisDirection != AxisDirection.down ||
        delta == 0 ||
        metrics.outOfRange) {
      return false;
    }
    // A short list may lose all of its scroll range if the bar collapses.
    if (visible &&
        metrics.maxScrollExtent - metrics.minScrollExtent <=
            widget.bar.preferredSize.height) {
      return false;
    }
    final show = metrics.extentBefore <= 0 || delta < 0;
    if (show != visible) setState(() => visible = show);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: Column(
          children: [
            ClipRect(
              child: AnimatedAlign(
                alignment: Alignment.bottomCenter,
                heightFactor: visible ? 1 : 0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: ExcludeSemantics(
                  excluding: !visible,
                  child: SizedBox(
                    height: widget.bar.preferredSize.height,
                    child: widget.bar,
                  ),
                ),
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: _onScroll,
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The same floating glass header for pages built with slivers.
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
    final silk = context.silk;
    return SliverAppBar(
      leading: _appBarBackButton(context),
      floating: true,
      snap: true,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: silk.label,
        ),
      ),
      centerTitle: true,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      forceMaterialTransparency: true,
      systemOverlayStyle: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      flexibleSpace: AppGlass(
        radius: 0,
        tint: silk.frostBg,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: silk.separator, width: 0.5),
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
