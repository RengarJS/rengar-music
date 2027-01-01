import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/glass_settings.dart';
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
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || trailing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 4, 8),
            child: Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title!,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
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
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
      ],
    );
  }
}

/// Clean Apple-style interactive list row replacing raw Material ListTile
/// in settings, profile, playlists, and sheets.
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
    this.minHeight = 52,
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
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle(
                    style: (theme.textTheme.bodyLarge ?? const TextStyle())
                        .copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: selected
                              ? scheme.primary
                              : enabled
                              ? scheme.onSurface
                              : scheme.onSurface.withValues(alpha: .42),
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
                                ? scheme.onSurfaceVariant
                                : scheme.onSurfaceVariant.withValues(
                                    alpha: .45,
                                  ),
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
                color: scheme.onSurfaceVariant.withValues(
                  alpha: enabled ? .55 : .28,
                ),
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
      highlightColor: dark
          ? Colors.white.withValues(alpha: .06)
          : Colors.black.withValues(alpha: .04),
      hoverColor: dark
          ? Colors.white.withValues(alpha: .035)
          : Colors.black.withValues(alpha: .025),
      child: content,
    );
  }
}

/// Liquid-glass toggle switch using `liquid_glass_widgets` (falling back to
/// a crisp Apple-style pill switch when glass effects are disabled).
class AppSwitch extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final isSimulator = ref.watch(deviceInfoProvider).isSimulator;
    return ValueListenableBuilder(
      valueListenable: GlassSettings.current,
      builder: (context, settings, _) {
        if (!settings.enabled) {
          final enabled = onChanged != null;
          return Semantics(
            toggled: value,
            enabled: enabled,
            label: semanticLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? () => onChanged!(!value) : null,
              child: Opacity(
                opacity: enabled ? 1.0 : 0.45,
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: 50,
                  height: 28,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: value
                        ? scheme.primary
                        : (dark
                              ? Colors.white.withValues(alpha: .20)
                              : Colors.black.withValues(alpha: .16)),
                  ),
                  child: AnimatedAlign(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: value
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      width: 23,
                      height: 23,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .18),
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
          );
        }
        return glass.GlassSwitch(
          value: value,
          onChanged: onChanged,
          activeColor: scheme.primary,
          width: 52,
          height: 28,
          quality: isSimulator ? glass.GlassQuality.minimal : null,
          semanticLabel: semanticLabel,
        );
      },
    );
  }
}

/// Apple-style settings row with a liquid-glass toggle switch.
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

/// Liquid-glass slider powered by `liquid_glass_widgets`.
class AppSlider extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final isSimulator = ref.watch(deviceInfoProvider).isSimulator;
    return ValueListenableBuilder(
      valueListenable: GlassSettings.current,
      builder: (context, settings, _) {
        if (!settings.enabled) {
          return Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: label,
            semanticFormatterCallback: semanticFormatterCallback,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          );
        }
        return glass.GlassSlider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: label,
          activeColor: scheme.primary,
          trackHeight: 6,
          thumbRadius: 14,
          quality: isSimulator ? glass.GlassQuality.minimal : null,
          semanticFormatterCallback: semanticFormatterCallback,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        );
      },
    );
  }
}

/// Animated inset-glass segmented control replacing Material SegmentedButton.
class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<({T value, String label})> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final index = options
        .indexWhere((o) => o.value == selected)
        .clamp(0, options.length - 1);
    final alignmentX = options.length <= 1
        ? 0.0
        : -1.0 + 2.0 * index / (options.length - 1);

    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: .07)
            : Colors.black.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: .08)
              : Colors.black.withValues(alpha: .05),
          width: 0.7,
        ),
      ),
      child: IntrinsicWidth(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedAlign(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(alignmentX, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / options.length,
                    heightFactor: 1,
                    child: const AppGlass.inset(child: SizedBox.expand()),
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
                        borderRadius: BorderRadius.circular(15),
                        splashFactory: NoSplash.splashFactory,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () => onChanged(option.value),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Center(
                            child: Text(
                              option.label,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: option.value == selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: option.value == selected
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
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

/// Sleek Apple-style circular checkbox row replacing Material CheckboxListTile.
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
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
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
                  color: value ? scheme.primary : Colors.transparent,
                  border: Border.all(
                    color: value
                        ? scheme.primary
                        : (dark
                              ? Colors.white.withValues(alpha: .32)
                              : Colors.black.withValues(alpha: .28)),
                    width: 1.5,
                  ),
                ),
                child: value
                    ? Icon(Icons.check, size: 14, color: scheme.onPrimary)
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Frosted glass capsule chip replacing Material ActionChip / InputChip.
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppGlass.inset(
      child: InkWell(
        customBorder: const StadiumBorder(),
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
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
                    fontWeight: selected && theme.brightness == Brightness.dark
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: selected ? scheme.actionForeground : scheme.onSurface,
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
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Refined soft-glass entry card used in Playlists and Profile grids/lists.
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
