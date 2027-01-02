import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:solar_icons/solar_icons.dart';

extension GlassControlColors on ColorScheme {
  Color get actionForeground =>
      brightness == Brightness.dark ? onSurface : primary;
}

/// Lightweight standard frosted glass surface (`BackdropFilter` + subtle
/// translucent fill + hairline rim) for floating functional chrome ONLY.
///
/// Replaces GPU-heavy liquid refraction shaders with crisp, fast blur that
/// gracefully degrades to solid tonal surfaces when frosted glass is disabled.
class AppGlass extends StatelessWidget {
  const AppGlass({
    super.key,
    required this.child,
    this.radius = 20,
    this.tint,
    this.panel = false,
    this.clear = false,
    this.capsules,
    this.showRim,
    this.luminous = false,
    this.frosted = false,
  });

  const AppGlass.inset({
    Key? key,
    required Widget child,
    bool luminous = false,
  }) : this(
         key: key,
         child: child,
         radius: 28,
         clear: true,
         capsules: const [],
         luminous: luminous,
       );

  factory AppGlass.insetIcon(
    Widget icon, {
    double diameter = 34,
    bool frosted = false,
  }) => AppGlass(
    clear: true,
    radius: diameter / 2,
    capsules: [Rect.fromLTWH(0, 0, diameter, diameter)],
    frosted: frosted,
    child: SizedBox.square(
      dimension: diameter,
      child: Center(child: icon),
    ),
  );

  /// Single source of truth for modal, dialog, sheet, and popover backgrounds.
  static Color overlayTint(BuildContext context) {
    final silk = context.silk;
    return silk.frostBgStrong;
  }

  /// Crisp hairline rim for frosted chrome surfaces.
  static Color rimColor(BuildContext context, {Color? accent}) {
    final silk = context.silk;
    if (accent != null) {
      return accent.withValues(alpha: silk.isDark ? 0.34 : 0.26);
    }
    return silk.frostBorder;
  }

  final List<Rect>? capsules;
  final Widget child;
  final double radius;
  final Color? tint;
  final bool panel, clear;
  final bool? showRim;

  /// When true on capsule surfaces, paints the luminous theme-tinted silk
  /// active indicator (subtle accent wash + crisp tinted hairline + soft glow).
  final bool luminous;

  /// When true on neutral capsule surfaces over colored artwork backgrounds,
  /// uses a translucent frosted fill in light mode instead of opaque porcelain.
  final bool frosted;

  static double _blurSigma(GlassSettings settings) {
    final raw = settings[GlassParameter.blur];
    if (raw <= 0) return 0.0;
    return (5.5 + math.sqrt(raw / 20.0) * 18.5).clamp(0.0, 24.0);
  }

  @override
  Widget build(BuildContext context) {
    final drawRim =
        showRim ?? (capsules == null && !clear && panel && radius > 0);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<GlassSettings>(
              valueListenable: GlassSettings.current,
              builder: (context, settings, _) {
                final silk = context.silk;
                final borderRadius = BorderRadius.circular(radius);

                // Capsule indicators & tactile icon pills (never stack BackdropFilter).
                if (capsules case final shapes?) {
                  return CustomPaint(
                    painter: _SilkCapsules(
                      shapes: shapes,
                      silk: silk,
                      luminous: luminous,
                      frosted: frosted,
                      glassEnabled: settings.enabled,
                      radius: radius,
                    ),
                  );
                }

                final baseColor =
                    tint ?? (panel ? silk.bgElevated : silk.frostBg);

                if (!settings.enabled) {
                  final solid = tint ?? (panel ? silk.bgElevated : silk.bgCell);
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: clear ? Colors.transparent : solid,
                      border: drawRim
                          ? Border.all(color: silk.separator, width: 0.8)
                          : null,
                      borderRadius: borderRadius,
                    ),
                  );
                }

                final opacityFactor =
                    (1 - settings[GlassParameter.transparency] / 100)
                        .clamp(0.0, 1.0);
                final alpha = clear
                    ? 0.0
                    : panel
                    ? (0.82 + 0.14 * opacityFactor).clamp(0.78, 0.96)
                    : (0.70 + 0.24 * opacityFactor).clamp(0.64, 0.94);

                final sigma = _blurSigma(settings);
                final decoration = BoxDecoration(
                  color: clear
                      ? Colors.transparent
                      : baseColor.withValues(alpha: alpha),
                  borderRadius: borderRadius,
                  border: drawRim
                      ? Border.all(color: rimColor(context), width: 0.8)
                      : null,
                );

                final surface = DecoratedBox(decoration: decoration);
                if (sigma <= 0.1) return surface;

                return ClipRRect(
                  borderRadius: borderRadius,
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                    child: surface,
                  ),
                );
              },
            ),
          ),
        ),
        Material(type: MaterialType.transparency, child: child),
      ],
    );
  }
}

class InsetGlassIconButton extends StatelessWidget {
  const InsetGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.diameter = 34,
    this.target = const Size.square(48),
    this.frosted = false,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double diameter;
  final Size target;
  final bool frosted;

  static ButtonStyle style(BuildContext context, double diameter) {
    final silk = context.silk;
    return ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      splashFactory: NoSplash.splashFactory,
      shape: WidgetStatePropertyAll(_InsetCircleBorder(diameter)),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.pressed)) return silk.fillActive;
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return silk.fillHover;
        }
        return Colors.transparent;
      }),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: target,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: style(context, diameter),
      icon: AppGlass.insetIcon(icon, diameter: diameter, frosted: frosted),
    ),
  );
}

// Keep Material ink inside the circular pill without shrinking the hit target.
class _InsetCircleBorder extends CircleBorder {
  const _InsetCircleBorder(this.diameter, {super.side, super.eccentricity});

  @override
  CircleBorder copyWith({BorderSide? side, double? eccentricity}) =>
      _InsetCircleBorder(
        diameter,
        side: side ?? this.side,
        eccentricity: eccentricity ?? this.eccentricity,
      );
  final double diameter;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()
        ..addOval(Rect.fromCircle(center: rect.center, radius: diameter / 2));
}

class InsetGlassButton extends StatelessWidget {
  const InsetGlassButton({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.border = const StadiumBorder(),
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final ShapeBorder border;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return InkWell(
      onTap: onTap,
      customBorder: border,
      mouseCursor: SystemMouseCursors.click,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      hoverColor: selected ? Colors.transparent : silk.fillHover,
      highlightColor: silk.fillActive,
      child: child,
    );
  }
}

/// GPU-lightweight painter for Acoustic Silk capsules:
/// - `luminous: true` paints the glowing theme-tinted silk active indicator
///   (replaces old murky inset refraction or stark black pills).
/// - `luminous: false` paints a clean, crisp tonal pill / circular icon well.
class _SilkCapsules extends CustomPainter {
  const _SilkCapsules({
    required this.shapes,
    required this.silk,
    required this.luminous,
    required this.frosted,
    required this.glassEnabled,
    required this.radius,
  });

  final List<Rect> shapes;
  final AppSilkColors silk;
  final bool luminous;
  final bool frosted;
  final bool glassEnabled;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rects = shapes.isEmpty ? [Offset.zero & size] : shapes;
    final path = Path();
    for (final rect in rects) {
      final r = math.min(radius, rect.shortestSide / 2);
      path.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
    }
    if (shapes.length == 2) {
      final left = shapes.first.center.dx < shapes.last.center.dx
          ? shapes.first
          : shapes.last;
      final right = identical(left, shapes.first) ? shapes.last : shapes.first;
      final gap = right.left - left.right;
      final r = left.shortestSide.clamp(0.0, right.shortestSide) / 2;
      if (gap < r && gap > -2 * r) {
        final a = left.right - left.height / 2;
        final b = right.left + right.height / 2;
        final x = (a + b) / 2;
        final y = size.height / 2;
        final neck = r * ((r - gap) / (2 * r)).clamp(0.0, 1.0);
        final dx = (b - a) / 4;
        path
          ..moveTo(a, y - r)
          ..cubicTo(x - dx, y - r, x - dx, y - neck, x, y - neck)
          ..cubicTo(x + dx, y - neck, x + dx, y - r, b, y - r)
          ..lineTo(b, y + r)
          ..cubicTo(x + dx, y + r, x + dx, y + neck, x, y + neck)
          ..cubicTo(x - dx, y + neck, x - dx, y + r, a, y + r)
          ..close();
      }
    }

    final bounds = path.getBounds();
    if (bounds.isEmpty) return;

    if (luminous) {
      // Soft luminous theme-tinted silk active capsule.
      canvas.drawShadow(
        path,
        silk.accentGlow.withValues(alpha: silk.isDark ? 0.34 : 0.24),
        6.0,
        true,
      );
      canvas.drawPath(
        path,
        Paint()..shader = silk.chipActiveGradient.createShader(bounds),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = silk.chipActiveBorder,
      );
      return;
    }

    // Crisp neutral tactile pill / circular icon button surface.
    final fill = glassEnabled
        ? (silk.isDark
              ? Colors.white.withValues(alpha: 0.085)
              : frosted
              ? Colors.black.withValues(alpha: 0.075)
              : Colors.white.withValues(alpha: 0.84))
        : silk.fill2;
    final border = glassEnabled
        ? (!silk.isDark && frosted
              ? Colors.white.withValues(alpha: 0.42)
              : silk.frostBorder)
        : silk.separator;
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = border,
    );
  }

  @override
  bool shouldRepaint(_SilkCapsules old) =>
      shapes != old.shapes ||
      silk != old.silk ||
      luminous != old.luminous ||
      frosted != old.frosted ||
      glassEnabled != old.glassEnabled ||
      radius != old.radius;
}

/// Lightweight elevated tonal squircle / pill container for icons and badges.
/// Preserves the public [RaisedGlass] API without expensive blur shaders.
class RaisedGlass extends StatelessWidget {
  const RaisedGlass({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.radius = 12,
    this.tint,
    this.accent,
    this.elevation = 1.0,
    this.borderWidth = 0.85,
  });

  factory RaisedGlass.icon(
    Widget icon, {
    Key? key,
    double size = 34,
    double radius = 10,
    Color? tint,
    Color? accent,
    double elevation = 1.0,
    double borderWidth = 0.85,
  }) => RaisedGlass(
    key: key,
    width: size,
    height: size,
    radius: radius,
    tint: tint,
    accent: accent,
    elevation: elevation,
    borderWidth: borderWidth,
    child: Center(child: icon),
  );

  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final Color? tint;
  final Color? accent;
  final double elevation;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GlassSettings>(
      valueListenable: GlassSettings.current,
      builder: (context, settings, _) {
        final silk = context.silk;
        final dark = silk.isDark;
        final elev = elevation.clamp(0.0, 2.0);
        final borderRadius = BorderRadius.circular(radius);

        final Color baseTop;
        final Color baseBottom;
        if (tint != null) {
          baseTop = Color.lerp(tint!, Colors.white, 0.08)!;
          baseBottom = tint!;
        } else if (accent != null) {
          baseTop = dark
              ? Color.lerp(silk.bgElevated, accent, 0.24)!
              : Color.lerp(Colors.white, accent, 0.14)!;
          baseBottom = dark
              ? Color.lerp(silk.bgCell, accent, 0.14)!
              : Color.lerp(silk.bgGrouped, accent, 0.08)!;
        } else {
          baseTop = dark ? silk.bgElevated : Colors.white;
          baseBottom = dark ? silk.bgCell : silk.bgGrouped;
        }

        final borderColor = tint != null
            ? Colors.white.withValues(alpha: dark ? 0.16 : 0.26)
            : accent != null
            ? accent!.withValues(alpha: dark ? 0.30 : 0.22)
            : silk.separator;

        final shadows = tint != null
            ? [
                if (elev > 0)
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (dark ? 0.32 : 0.22) * elev.clamp(0.0, 1.3),
                    ),
                    blurRadius: 10 * elev,
                    spreadRadius: -3,
                    offset: Offset(0, 4 * elev),
                  ),
              ]
            : (settings.enabled && elev > 0)
            ? [
                BoxShadow(
                  color: (accent ?? Colors.black).withValues(
                    alpha: (dark ? 0.28 : 0.08) * elev.clamp(0.0, 1.3),
                  ),
                  blurRadius: 8 * elev,
                  offset: Offset(0, 2.5 * elev),
                ),
              ]
            : const <BoxShadow>[];

        final content = padding != null
            ? Padding(padding: padding!, child: child)
            : child;

        final body = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [baseTop, baseBottom],
            ),
            borderRadius: borderRadius,
            border: borderWidth > 0
                ? Border.all(color: borderColor, width: borderWidth)
                : null,
            boxShadow: shadows,
          ),
          child: content,
        );

        if (width != null || height != null) {
          return SizedBox(width: width, height: height, child: body);
        }
        return body;
      },
    );
  }
}

/// Unified frosted alert dialog used across the app.
class GlassAlertDialog extends StatelessWidget {
  const GlassAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.contentPadding,
    this.insetPadding,
    this.scrollable = false,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsets? insetPadding;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    final hasTitle = title != null;
    final hasContent = content != null;
    final hasActions = actions != null && actions!.isNotEmpty;

    Widget? contentWidget;
    if (hasContent) {
      final padded = Padding(
        padding:
            contentPadding ??
            EdgeInsets.fromLTRB(
              22,
              hasTitle ? 0 : 22,
              22,
              hasActions ? 18 : 22,
            ),
        child: DefaultTextStyle(
          style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
            color: silk.label.withValues(alpha: .88),
            height: 1.5,
          ),
          child: content!,
        ),
      );
      contentWidget = Flexible(
        child: scrollable ? SingleChildScrollView(child: padded) : padded,
      );
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding:
          insetPadding ??
          const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            boxShadow: silk.popoverShadows,
          ),
          child: AppGlass(
            radius: 26,
            panel: true,
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasTitle)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        22,
                        22,
                        22,
                        hasContent ? 12 : (hasActions ? 16 : 22),
                      ),
                      child: Semantics(
                        header: true,
                        child: DefaultTextStyle(
                          style:
                              (theme.textTheme.titleLarge ?? const TextStyle())
                                  .copyWith(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                    color: silk.label,
                                  ),
                          child: title!,
                        ),
                      ),
                    ),
                  ?contentWidget,
                  if (hasActions)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        spacing: 8,
                        overflowSpacing: 8,
                        overflowAlignment: OverflowBarAlignment.end,
                        children: actions!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean porcelain / obsidian inset-grouped surface card for content sections.
/// Never applies backdrop blur inside scrollable lists.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.margin,
    this.clipBehavior,
    this.color,
    this.elevation,
    this.shape,
    this.radius = 16,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final Clip? clipBehavior;
  final Color? color;
  final double? elevation;
  final ShapeBorder? shape;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final bg = color ?? silk.bgCell;
    final borderRadius = shape is RoundedRectangleBorder
        ? (shape as RoundedRectangleBorder).borderRadius
        : BorderRadius.circular(radius);

    final container = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: borderRadius,
        border: Border.all(color: silk.separator, width: 0.75),
        boxShadow: silk.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xff18120c).withValues(alpha: .035),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior ?? Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
    if (margin == null || margin == EdgeInsets.zero) return container;
    return Padding(padding: margin!, child: container);
  }
}

enum _GlassButtonVariant { primary, secondary, destructive, ghost }

/// Unified Acoustic Silk button system:
/// - `primary`: luminous theme-gradient pill with soft glow and crisp white ink.
/// - `secondary`: tonal surface pill with subtle hairline border.
/// - `destructive`: crimson-tinted tonal pill with accessible red ink.
/// - `ghost`: clean borderless action button.
class GlassButton extends StatefulWidget {
  const GlassButton.primary({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.compact = false,
    this.expanded = false,
    this.radius = 999,
    this.foregroundColor,
  }) : _variant = _GlassButtonVariant.primary;

  const GlassButton.secondary({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.compact = false,
    this.expanded = false,
    this.radius = 999,
    this.foregroundColor,
  }) : _variant = _GlassButtonVariant.secondary;

  const GlassButton.destructive({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.compact = false,
    this.expanded = false,
    this.radius = 999,
    this.foregroundColor,
  }) : _variant = _GlassButtonVariant.destructive;

  const GlassButton.ghost({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.compact = false,
    this.expanded = false,
    this.radius = 999,
    this.foregroundColor,
  }) : _variant = _GlassButtonVariant.ghost;

  final VoidCallback? onPressed;
  final Widget label;
  final Widget? icon;
  final bool compact;
  final bool expanded;
  final double radius;
  final Color? foregroundColor;
  final _GlassButtonVariant _variant;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final enabled = widget.onPressed != null;
    final pad = widget.compact
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 7)
        : const EdgeInsets.symmetric(horizontal: 18, vertical: 10);
    final minHeight = widget.compact ? 34.0 : 40.0;
    final borderRadius = BorderRadius.circular(widget.radius);
    final shape = RoundedRectangleBorder(borderRadius: borderRadius);

    if (widget._variant == _GlassButtonVariant.ghost) {
      final fg =
          widget.foregroundColor ??
          (enabled ? silk.label2 : silk.label2.withValues(alpha: .42));
      final style = ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(fg),
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        padding: WidgetStatePropertyAll(pad),
        minimumSize: WidgetStatePropertyAll(
          Size(widget.expanded ? double.infinity : 0, minHeight),
        ),
        tapTargetSize: widget.compact
            ? MaterialTapTargetSize.shrinkWrap
            : MaterialTapTargetSize.padded,
        shape: WidgetStatePropertyAll(shape),
        textStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: widget.compact ? 13.5 : 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return Colors.transparent;
          if (states.contains(WidgetState.pressed)) return silk.fillActive;
          if (states.contains(WidgetState.hovered)) return silk.fillHover;
          return Colors.transparent;
        }),
      );
      return widget.icon != null
          ? TextButton.icon(
              onPressed: widget.onPressed,
              style: style,
              icon: widget.icon!,
              label: widget.label,
            )
          : TextButton(
              onPressed: widget.onPressed,
              style: style,
              child: widget.label,
            );
    }

    final isPrimary = widget._variant == _GlassButtonVariant.primary;
    final isDestructive = widget._variant == _GlassButtonVariant.destructive;
    final fgColor =
        widget.foregroundColor ??
        (isPrimary
            ? Colors.white
            : isDestructive
            ? silk.red
            : silk.label);
    final buttonHeight = widget.compact ? 34.0 : 42.0;

    final style = ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStatePropertyAll(fgColor),
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      splashFactory: NoSplash.splashFactory,
      padding: WidgetStatePropertyAll(pad),
      minimumSize: WidgetStatePropertyAll(
        Size(widget.expanded ? double.infinity : 0, buttonHeight),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStatePropertyAll(shape),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontSize: widget.compact ? 13.5 : 14.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.pressed)) {
          return isPrimary
              ? Colors.white.withValues(alpha: .16)
              : isDestructive
              ? silk.red.withValues(alpha: .16)
              : silk.fillActive;
        }
        if (states.contains(WidgetState.hovered)) {
          return isPrimary
              ? Colors.white.withValues(alpha: .08)
              : isDestructive
              ? silk.red.withValues(alpha: .08)
              : silk.fillHover;
        }
        return Colors.transparent;
      }),
    );

    final button = widget.icon != null
        ? FilledButton.icon(
            onPressed: widget.onPressed,
            style: style,
            icon: widget.icon!,
            label: widget.label,
          )
        : FilledButton(
            onPressed: widget.onPressed,
            style: style,
            child: widget.label,
          );

    final BoxDecoration surfaceDecoration;
    if (isPrimary) {
      surfaceDecoration = BoxDecoration(
        gradient: silk.primaryButtonGradient,
        borderRadius: borderRadius,
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: silk.accentGlow.withValues(alpha: 0.36),
                  blurRadius: 16,
                  spreadRadius: -4,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      );
    } else if (isDestructive) {
      surfaceDecoration = BoxDecoration(
        color: silk.red.withValues(alpha: silk.isDark ? 0.16 : 0.10),
        borderRadius: borderRadius,
        border: Border.all(
          color: silk.red.withValues(alpha: silk.isDark ? 0.32 : 0.24),
          width: 0.85,
        ),
      );
    } else {
      surfaceDecoration = BoxDecoration(
        color: silk.isDark
            ? Colors.white.withValues(alpha: 0.085)
            : Colors.white.withValues(alpha: 0.88),
        borderRadius: borderRadius,
        border: Border.all(color: silk.separator, width: 0.85),
        boxShadow: silk.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xff18120c).withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
      );
    }

    final animated = Listener(
      onPointerDown: enabled ? (_) => _setPressed(true) : null,
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: enabled ? 1.0 : 0.45,
          duration: const Duration(milliseconds: 140),
          child: DecoratedBox(decoration: surfaceDecoration, child: button),
        ),
      ),
    );

    return widget.expanded
        ? SizedBox(width: double.infinity, child: animated)
        : animated;
  }
}

class GlassPlayAllButton extends StatelessWidget {
  const GlassPlayAllButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => GlassButton.primary(
    compact: true,
    onPressed: onPressed,
    icon: const Icon(SolarIconsBold.play, size: 15),
    label: const Text('播放全部'),
  );
}

SnackBar glassSnackBar({required Widget content}) => SnackBar(
  elevation: 0,
  backgroundColor: Colors.transparent,
  behavior: SnackBarBehavior.floating,
  padding: EdgeInsets.zero,
  content: Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return AppGlass(
        radius: 18,
        panel: true,
        tint: colors.inverseSurface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: DefaultTextStyle(
            style: DefaultTextStyle.of(
              context,
            ).style.copyWith(color: colors.onInverseSurface),
            child: content,
          ),
        ),
      );
    },
  ),
);
