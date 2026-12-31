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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = color ?? scheme.primary;
    final enabled = onPressed != null;
    final iconColor = enabled
        ? accent
        : (color ?? scheme.onSurface).withValues(alpha: .38);

    return SizedBox.fromSize(
      size: target,
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: enabled
                    ? accent.withValues(alpha: dark ? .14 : .08)
                    : scheme.surfaceContainerHighest.withValues(alpha: .4),
              ),
            ),
          ),
          InsetGlassIconButton(
            tooltip: tooltip,
            onPressed: onPressed,
            diameter: diameter,
            target: target,
            icon: Icon(
              SolarIconsOutline.refresh,
              size: iconSize,
              color: iconColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Polished empty/status view supporting full-area, framed card, and compact section layouts.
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
    final dark = theme.brightness == Brightness.dark;
    final accent = accentColor ?? foregroundColor ?? scheme.primary;
    final titleColor = foregroundColor ?? scheme.onSurface;
    final detailColor = foregroundColor != null
        ? foregroundColor!.withValues(alpha: .72)
        : scheme.onSurfaceVariant;

    if (_compact) {
      final row = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _EmptyStateEmblem(
            icon: icon,
            accent: accent,
            compact: true,
            dark: dark,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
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
          if (action != null) ...[
            const SizedBox(width: 10),
            action!,
          ],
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
      return Container(
        width: double.infinity,
        padding:
            padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: dark ? .09 : .05),
              scheme.surfaceContainerLow,
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: dark ? .30 : .42),
          ),
        ),
        child: row,
      );
    }

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _EmptyStateEmblem(
          icon: icon,
          accent: accent,
          compact: false,
          dark: dark,
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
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
        if (action != null) ...[
          const SizedBox(height: 16),
          action!,
        ],
      ],
    );

    if (!framed) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
            child: column,
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: dark ? .10 : .055),
            scheme.surfaceContainerLow,
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: dark ? .32 : .45),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding:
                padding ??
                const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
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
    required this.accent,
    required this.compact,
    required this.dark,
  });

  final IconData icon;
  final Color accent;
  final bool compact;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final outerSize = compact ? 44.0 : 84.0;
    final ringSize = compact ? 44.0 : 68.0;
    final coreSize = compact ? 34.0 : 50.0;
    final iconSize = compact ? 18.0 : 25.0;

    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: outerSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!compact)
              Container(
                width: outerSize,
                height: outerSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(alpha: dark ? .20 : .13),
                      accent.withValues(alpha: 0),
                    ],
                    stops: const [.2, 1],
                  ),
                ),
              ),
            Container(
              width: ringSize,
              height: ringSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: dark ? .10 : .065),
                border: Border.all(
                  color: accent.withValues(alpha: dark ? .20 : .14),
                ),
              ),
            ),
            if (!compact) ...[
              Positioned(
                top: 9,
                right: 10,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: dark ? .40 : .30),
                  ),
                ),
              ),
              Positioned(
                bottom: 12,
                left: 11,
                child: Container(
                  width: 4.5,
                  height: 4.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: dark ? .26 : .18),
                  ),
                ),
              ),
            ],
            ValueListenableBuilder(
              valueListenable: GlassSettings.current,
              builder: (context, settings, _) {
                final iconWidget = Icon(icon, size: iconSize, color: accent);
                if (settings.enabled) {
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: dark ? .12 : .07),
                    ),
                    child: AppGlass.insetIcon(iconWidget, diameter: coreSize),
                  );
                }
                return Container(
                  width: coreSize,
                  height: coreSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: dark ? .18 : .11),
                  ),
                  child: Center(child: iconWidget),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
