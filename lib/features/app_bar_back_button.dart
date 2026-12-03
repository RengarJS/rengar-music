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
Widget? appBarBackButton(BuildContext context) {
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
      child: TooltipVisibility(visible: false, child: BackButton()),
    ),
  );
}
