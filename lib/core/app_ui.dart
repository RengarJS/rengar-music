import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:solar_icons/solar_icons.dart';

/// Apple-style inset-grouped section card with optional header/footer captions
/// and automatic hairline dividers between children.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.children,
    this.title,
    this.footer,
    this.trailing,
    this.dividerIndent = 16,
    this.radius = 18,
    this.padding,
  });

  final List<Widget> children;
  final String? title;
  final String? footer;
  final Widget? trailing;
  final double dividerIndent;
  final double radius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || trailing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title!,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                        color: silk.label2,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                ?trailing,
              ],
            ),
          ),
        GlassCard(
          radius: radius,
          child: Padding(
            padding: padding ?? EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, child) in children.indexed) ...[
                  if (index > 0)
                    Padding(
                      padding: EdgeInsets.only(left: dividerIndent, right: 16),
                      child: const Divider(height: 0.5, thickness: 0.5),
                    ),
                  child,
                ],
              ],
            ),
          ),
        ),
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              footer!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: silk.label2,
                height: 1.45,
              ),
            ),
          ),
      ],
    );
  }
}

/// Clean Apple-style interactive list row for settings, profile, playlists,
/// and sheets.
class AppListRow extends StatelessWidget {
  const AppListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.showChevron = false,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.selected = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.minHeight = 54,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool selected;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;

    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 13)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle(
                    style: (theme.textTheme.bodyLarge ?? const TextStyle())
                        .copyWith(
                          fontSize: 14.8,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? silk.accentText
                              : enabled
                              ? silk.label
                              : silk.label.withValues(alpha: .42),
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: title,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    DefaultTextStyle(
                      style: (theme.textTheme.bodySmall ?? const TextStyle())
                          .copyWith(
                            fontSize: 12.5,
                            color: enabled
                                ? silk.label2
                                : silk.label2.withValues(alpha: .45),
                            height: 1.35,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      child: subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                SolarIconsOutline.altArrowRight,
                size: 16,
                color: silk.label2.withValues(alpha: enabled ? .55 : .28),
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap == null && onLongPress == null) return content;

    return InkWell(
      onTap: enabled ? onTap : null,
      onLongPress: enabled ? onLongPress : null,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: silk.fillActive,
      hoverColor: silk.fillHover,
      child: content,
    );
  }
}

/// Crisp Apple-style animated toggle switch (zero shader overhead).
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final enabled = onChanged != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Semantics(
      toggled: value,
      enabled: enabled,
      label: semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => onChanged!(!value) : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: 48,
              height: 28,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: value ? silk.accentFill : silk.switchOff,
                boxShadow: value
                    ? [
                        BoxShadow(
                          color: silk.accentGlow.withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: AnimatedAlign(
                duration: duration,
                curve: Curves.easeOutCubic,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 23,
                  height: 23,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 4,
                        offset: const Offset(0, 1.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Apple-style settings row with an animated toggle switch.
class AppSwitchRow extends StatelessWidget {
  const AppSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: AppListRow(
      leading: leading,
      title: title,
      subtitle: subtitle,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: AppSwitch(value: value, onChanged: onChanged),
    ),
  );
}

/// Lightweight Hi-Fi precision slider replacing shader-backed GlassSlider.
class AppSlider extends StatelessWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
    this.semanticFormatterCallback,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final SemanticFormatterCallback? semanticFormatterCallback;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4.5,
        activeTrackColor: silk.accent,
        inactiveTrackColor: silk.fill,
        thumbColor: Colors.white,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 8.5,
          elevation: 2.0,
          pressedElevation: 3.5,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        overlayColor: silk.accentSoft,
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
      ),
      child: Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        semanticFormatterCallback: semanticFormatterCallback,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

/// Animated Acoustic Silk segmented control with a luminous active pill and
/// crisp text contrast. Set [frosted] for translucent headers over artwork.
class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.height = 36,
    this.frosted = false,
  });

  final List<({T value, String label})> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final scheme = Theme.of(context).colorScheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final index = options
        .indexWhere((o) => o.value == selected)
        .clamp(0, options.length - 1);
    final alignmentX = options.length <= 1
        ? 0.0
        : -1.0 + 2.0 * index / (options.length - 1);
    const inset = 3.0;
    final outerRadius = height / 2;
    final innerRadius = outerRadius - inset;

    final trackColor = frosted
        ? (silk.isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.075))
        : silk.segmentTrack;
    final trackBorderColor = frosted
        ? (silk.isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.42))
        : silk.separator;

    final pillDecoration = frosted
        ? BoxDecoration(
            color: silk.isDark
                ? Colors.white.withValues(alpha: 0.20)
                : Colors.white.withValues(alpha: 0.36),
            borderRadius: BorderRadius.circular(innerRadius),
            border: Border.all(
              color: silk.isDark
                  ? Colors.white.withValues(alpha: 0.18)
                  : Colors.white.withValues(alpha: 0.48),
              width: 0.65,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: silk.isDark ? 0.24 : 0.06,
                ),
                blurRadius: silk.isDark ? 6 : 5,
                offset: Offset(0, silk.isDark ? 1.5 : 1),
              ),
            ],
          )
        : BoxDecoration(
            gradient: silk.chipActiveGradient,
            borderRadius: BorderRadius.circular(innerRadius),
            border: Border.all(color: silk.chipActiveBorder, width: 0.8),
            boxShadow: [
              BoxShadow(
                color: silk.accentGlow.withValues(
                  alpha: silk.isDark ? 0.22 : 0.14,
                ),
                blurRadius: 6,
                spreadRadius: -2,
                offset: const Offset(0, 2),
              ),
              if (!silk.isDark)
                BoxShadow(
                  color: const Color(0xff18120c).withValues(alpha: 0.04),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
            ],
          );

    final selectedTextColor = frosted ? scheme.onSurface : silk.accentText;
    final unselectedTextColor = frosted
        ? scheme.onSurfaceVariant
        : silk.label2;

    return Container(
      height: height,
      padding: const EdgeInsets.all(inset),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(outerRadius),
        border: Border.all(color: trackBorderColor, width: 0.7),
      ),
      child: IntrinsicWidth(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedAlign(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(alignmentX, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / options.length,
                    heightFactor: 1,
                    child: DecoratedBox(decoration: pillDecoration),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in options)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: option.value == selected,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(innerRadius),
                        splashFactory: NoSplash.splashFactory,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () {
                          if (option.value != selected) {
                            HapticFeedback.selectionClick();
                          }
                          onChanged(option.value);
                        },
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: frosted ? 13 : 14,
                          ),
                          child: Center(
                            child: MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.2,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: AnimatedDefaultTextStyle(
                                  duration: duration,
                                  curve: Curves.easeOutCubic,
                                  style: TextStyle(
                                    fontSize: frosted ? 12.5 : 13,
                                    height: 1.15,
                                    fontWeight: option.value == selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: option.value == selected
                                        ? selectedTextColor
                                        : unselectedTextColor,
                                    fontFamily: '.AppleSystem',
                                  ),
                                  child: Text(
                                    option.label,
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Sleek Apple-style circular checkbox row.
class AppCheckRow extends StatelessWidget {
  const AppCheckRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    return Semantics(
      checked: value,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                width: 21,
                height: 21,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: value ? silk.accentFill : Colors.transparent,
                  border: Border.all(
                    color: value ? silk.accentFill : silk.separatorStrong,
                    width: 1.5,
                  ),
                ),
                child: value
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(color: silk.label),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Acoustic Silk capsule chip with luminous theme-tinted selected state.
class AppGlassChip extends StatelessWidget {
  const AppGlassChip({
    super.key,
    required this.label,
    required this.onTap,
    this.onDeleted,
    this.deleteTooltip,
    this.selected = false,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onDeleted;
  final String? deleteTooltip;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: selected ? silk.chipActiveGradient : null,
        color: selected ? null : silk.fill2,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected ? silk.chipActiveBorder : silk.separator,
          width: 0.9,
        ),
        boxShadow: selected ? silk.chipActiveShadows : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const StadiumBorder(),
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          hoverColor: selected ? Colors.transparent : silk.fillHover,
          highlightColor: silk.fillActive,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              7,
              onDeleted != null ? 8 : 14,
              7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? silk.accentText : silk.label,
                    ),
                  ),
                ),
                if (onDeleted != null) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: deleteTooltip ?? '删除',
                    child: InkResponse(
                      radius: 14,
                      onTap: onDeleted,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.close,
                          size: 14,
                          color: selected ? silk.accentText : silk.label2,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Refined entry card used in Playlists and Mine grids/lists.
class AppEntryCard extends StatelessWidget {
  const AppEntryCard({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showChevron = true,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GlassCard(
    radius: 16,
    child: AppListRow(
      leading: leading,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      showChevron: showChevron,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      minHeight: 62,
    ),
  );
}
