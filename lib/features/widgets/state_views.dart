import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:solar_icons/solar_icons.dart';

/// Unified refresh icon button used for retry and reload actions across the app.
class RetryRefreshButton extends StatelessWidget {
  const RetryRefreshButton({
    super.key,
    required this.onPressed,
    this.tooltip = '重试',
    this.diameter = 44,
    this.iconSize = 22,
    this.target = const Size.square(48),
    this.color,
  });

  const RetryRefreshButton.compact({
    super.key,
    required this.onPressed,
    this.tooltip = '重试',
    this.diameter = 36,
    this.iconSize = 19,
    this.target = const Size.square(40),
    this.color,
  });

  final VoidCallback? onPressed;
  final String tooltip;
  final double diameter;
  final double iconSize;
  final Size target;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    final enabled = onPressed != null;
    final iconColor = enabled
        ? accent
        : (color ?? scheme.onSurface).withValues(alpha: .38);

    return InsetGlassIconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      diameter: diameter,
      target: target,
      icon: Icon(SolarIconsOutline.refresh, size: iconSize, color: iconColor),
    );
  }
}

/// Clean Apple-style empty/status view supporting full-area, grouped-card, and
/// compact section layouts without noisy color-gradient backdrops.
class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.framed = false,
    this.accentColor,
    this.foregroundColor,
    this.padding,
  }) : _compact = false;

  const EmptyStateView.compact({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.framed = true,
    this.accentColor,
    this.foregroundColor,
    this.padding,
  }) : _compact = true;

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  final bool framed;
  final Color? accentColor;
  final Color? foregroundColor;
  final EdgeInsetsGeometry? padding;
  final bool _compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final iconTint =
        accentColor ??
        foregroundColor ??
        scheme.onSurfaceVariant.withValues(alpha: .88);
    final titleColor = foregroundColor ?? scheme.onSurface;
    final detailColor = foregroundColor != null
        ? foregroundColor!.withValues(alpha: .72)
        : scheme.onSurfaceVariant;

    if (_compact) {
      final row = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _EmptyStateEmblem(icon: icon, color: iconTint, compact: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: detailColor,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 10), action!],
        ],
      );
      if (!framed) {
        return Padding(
          padding:
              padding ??
              const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: row,
        );
      }
      return GlassCard(
        radius: 18,
        child: Padding(
          padding:
              padding ??
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: row,
        ),
      );
    }

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _EmptyStateEmblem(icon: icon, color: iconTint, compact: false),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
            color: titleColor,
          ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: detailColor,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
        if (action != null) ...[const SizedBox(height: 18), action!],
      ],
    );

    if (!framed) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
            child: column,
          ),
        ),
      );
    }

    return GlassCard(
      radius: 20,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: column,
          ),
        ),
      ),
    );
  }
}

class _EmptyStateEmblem extends StatelessWidget {
  const _EmptyStateEmblem({
    required this.icon,
    required this.color,
    required this.compact,
  });

  final IconData icon;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final diameter = compact ? 40.0 : 54.0;
    final iconSize = compact ? 19.0 : 25.0;

    return ExcludeSemantics(
      child: ValueListenableBuilder(
        valueListenable: GlassSettings.current,
        builder: (context, settings, _) {
          final iconWidget = Icon(icon, size: iconSize, color: color);
          if (settings.enabled) {
            return AppGlass.insetIcon(iconWidget, diameter: diameter);
          }
          return Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark
                  ? Colors.white.withValues(alpha: .07)
                  : Colors.black.withValues(alpha: .045),
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: .10)
                    : Colors.black.withValues(alpha: .07),
                width: 0.8,
              ),
            ),
            child: Center(child: iconWidget),
          );
        },
      ),
    );
  }
}
