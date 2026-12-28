import 'package:rengar_music/core/app_glass.dart';
import 'package:material_ui/material_ui.dart';

/// Consistent height and safe area for bottom sheets opened from the player.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AppGlass(
    panel: true,
    radius: 24,
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: SafeArea(top: false, child: child),
    ),
  );
}

/// Shared title row for action sheets opened from the player.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}
