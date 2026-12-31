import 'package:rengar_music/core/app_glass.dart';
import 'package:material_ui/material_ui.dart';

/// Consistent height, safe area, grabber pill, and unified liquid-glass surface
/// for bottom sheets across the app.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.child, this.heightFactor = .75});

  final Widget child;
  final double? heightFactor;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final content = Column(
      mainAxisSize: heightFactor == null ? MainAxisSize.min : MainAxisSize.max,
      children: [
        const SizedBox(height: 10),
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: .24)
                : Colors.black.withValues(alpha: .16),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(height: 4),
        if (heightFactor == null)
          Flexible(child: SafeArea(top: false, child: child))
        else
          Expanded(child: SafeArea(top: false, child: child)),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .42 : .14),
            blurRadius: 32,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: AppGlass(
          panel: true,
          radius: 26,
          child: heightFactor == null
              ? content
              : SizedBox(
                  height: MediaQuery.sizeOf(context).height * heightFactor!,
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// Shared title row for action sheets opened from the player and lists.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
        const Divider(height: 0.5, thickness: 0.5),
      ],
    );
  }
}
