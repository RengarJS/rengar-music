import 'dart:math' as math;

import 'package:solar_icons/solar_icons.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/glass_settings.dart';

extension GlassControlColors on ColorScheme {
  Color get actionForeground =>
      brightness == Brightness.dark ? onSurface : primary;
}

class AppGlass extends ConsumerWidget {
  const AppGlass({
    super.key,
    required this.child,
    this.radius = 20,
    this.tint,
    this.panel = false,
    this.clear = false,
    this.capsules,
    this.showRim,
  });

  const AppGlass.inset({Key? key, required Widget child})
    : this(key: key, child: child, radius: 28, clear: true, capsules: const []);

  factory AppGlass.insetIcon(Widget icon, {double diameter = 34}) => AppGlass(
    clear: true,
    radius: diameter / 2,
    capsules: [Rect.fromLTWH(0, 0, diameter, diameter)],
    child: SizedBox.square(
      dimension: diameter,
      child: Center(child: icon),
    ),
  );

  /// Single source of truth for all modal, dialog, bottom sheet, side sheet,
  /// dropdown, and popup glass backgrounds.
  static Color overlayTint(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return theme.dialogTheme.backgroundColor ??
        (dark ? const Color(0xff242426) : const Color(0xfff9f9fb));
  }

  /// Subtle specular hairline rim around rounded liquid glass surfaces.
  static Color rimColor(BuildContext context, {Color? accent}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (accent != null) {
      return Color.lerp(
        accent,
        dark ? Colors.white : Colors.white,
        dark ? .35 : .45,
      )!.withValues(alpha: dark ? .30 : .42);
    }
    return dark
        ? Colors.white.withValues(alpha: .13)
        : Colors.black.withValues(alpha: .08);
  }

  final List<Rect>? capsules;
  final Widget child;
  final double radius;
  final Color? tint;
  final bool panel, clear;
  final bool? showRim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSimulator = ref.watch(deviceInfoProvider).isSimulator;
    final drawRim =
        showRim ?? (capsules == null && !clear && panel && radius > 0);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: GlassSettings.current,
              builder: (context, settings, child) {
                final theme = Theme.of(context);
                final dark = theme.brightness == Brightness.dark;
                final color =
                    tint ??
                    (panel ? overlayTint(context) : theme.colorScheme.surface);
                if (!settings.enabled) {
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: capsules == null ? color : null,
                      border: capsules == null
                          ? drawRim
                                ? Border.all(
                                    color: rimColor(context),
                                    width: 0.85,
                                  )
                                : null
                          : Border.all(
                              color: theme.colorScheme.outline.withValues(
                                alpha: .6,
                              ),
                              width: 0.9,
                            ),
                      borderRadius: BorderRadius.circular(radius),
                    ),
                    child: child,
                  );
                }
                if (capsules case final shapes?) {
                  return CustomPaint(
                    painter: _InsetCapsules(
                      shapes,
                      dark,
                      settings[GlassParameter.light] / 100,
                    ),
                  );
                }
                final opacity = 1 - settings[GlassParameter.transparency] / 100;
                // Keep text on modal surfaces readable over underlying content.
                final alpha = clear
                    ? 0.0
                    : panel
                    ? .60 + .40 * opacity
                    : opacity;
                final optics = glass.LiquidGlassSettings(
                  blur: settings[GlassParameter.blur].toDouble(),
                  thickness: settings[GlassParameter.thickness].toDouble(),
                  refractiveIndex: settings[GlassParameter.refraction] / 100,
                  lightIntensity: settings[GlassParameter.light] / 100,
                );
                final surface = glass.AdaptiveGlass(
                  // Simulator Metal cannot bind the premium shader's buffers.
                  quality: isSimulator
                      ? glass.GlassQuality.minimal
                      : glass.GlassQuality.premium,
                  shape: glass.LiquidRoundedSuperellipse(borderRadius: radius),
                  settings: optics,
                  child: ColoredBox(color: color.withValues(alpha: alpha)),
                );
                if (!drawRim) return surface;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    surface,
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: rimColor(context),
                          width: 0.85,
                        ),
                      ),
                    ),
                  ],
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
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double diameter;
  final Size target;

  static ButtonStyle style(BuildContext context, double diameter) {
    final primary = Theme.of(context).colorScheme.primary;
    return ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      splashFactory: NoSplash.splashFactory,
      shape: WidgetStatePropertyAll(_InsetCircleBorder(diameter)),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.pressed)) {
          return primary.withValues(alpha: .15);
        }
        if (states.contains(WidgetState.focused)) {
          return primary.withValues(alpha: .12);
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
      icon: AppGlass.insetIcon(icon, diameter: diameter),
    ),
  );
}

// Keep Material ink inside the recess without shrinking the hit target.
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      customBorder: border,
      mouseCursor: SystemMouseCursors.click,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      hoverColor: selected
          ? Colors.transparent
          : (dark
                ? Colors.white.withValues(alpha: .04)
                : Colors.black.withValues(alpha: .03)),
      highlightColor: dark
          ? Colors.white.withValues(alpha: .07)
          : Colors.black.withValues(alpha: .05),
      child: child,
    );
  }
}

class _InsetCapsules extends CustomPainter {
  const _InsetCapsules(this.shapes, this.dark, this.light);
  final bool dark;
  final double light;
  final List<Rect> shapes;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (final rect in shapes.isEmpty ? [Offset.zero & size] : shapes) {
      path.addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      );
    }
    if (shapes.length == 2) {
      final left = shapes.first.center.dx < shapes.last.center.dx
          ? shapes.first
          : shapes.last;
      final right = identical(left, shapes.first) ? shapes.last : shapes.first;
      final gap = right.left - left.right;
      final r = left.shortestSide.clamp(0.0, right.shortestSide) / 2;
      if (gap < r && gap > -2 * r) {
        final a = left.right - left.height / 2,
            b = right.left + right.height / 2;
        final x = (a + b) / 2, y = size.height / 2;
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
    // Paint the merged selection once so overlapping tabs share the same tint.
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect((Offset.zero & size).inflate(16)),
      path,
    );
    canvas.save();
    canvas.clipPath(path);
    canvas.drawPaint(
      Paint()..color = dark ? const Color(0x24ffffff) : const Color(0xe6ffffff),
    );
    void inset(double dy, double sigma, Color color) {
      canvas.drawPath(
        outside.shift(Offset(0, dy)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
      );
    }

    inset(2, 3, Colors.black.withValues(alpha: dark ? .58 : .15));
    inset(.8, .75, Colors.black.withValues(alpha: dark ? .42 : .10));
    inset(-1.3, 1, Colors.white.withValues(alpha: light * (dark ? .38 : 1)));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetCapsules old) =>
      shapes != old.shapes || dark != old.dark || light != old.light;
}

/// Reusable convex / raised glass surface matching the top-down lighting used
/// by recessed [AppGlass.inset] capsules.
///
/// Draws layered outer drop shadows, a translucent dome sheen, inner bevel
/// highlights, and a directional specular rim without stacking backdrop
/// shaders, so it stays crisp and lightweight inside lists and [GlassCard]s.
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

  /// Convenience constructor for square/squircle or circular raised glass icons.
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

  /// Scales outer drop shadow and inner bevel depth (typically 0.5–1.5).
  final double elevation;
  final double borderWidth;

  List<BoxShadow> _shadows(bool dark, double light, double elev) {
    if (elev <= 0) return const [];
    if (dark) {
      return [
        BoxShadow(
          color: Colors.black.withValues(alpha: (.46 * elev).clamp(0, 1)),
          blurRadius: 6.5 * elev,
          offset: Offset(0, 2.8 * elev),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: (.34 * elev).clamp(0, 1)),
          blurRadius: 2.0 * elev,
          offset: Offset(0, 1.0 * elev),
        ),
        if (accent != null)
          BoxShadow(
            color: accent!.withValues(alpha: (.18 * elev).clamp(0, 1)),
            blurRadius: 5.5 * elev,
            offset: Offset(0, 2.2 * elev),
          ),
      ];
    }
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: (.10 * elev).clamp(0, 1)),
        blurRadius: 5.5 * elev,
        offset: Offset(0, 2.2 * elev),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: (.08 * elev).clamp(0, 1)),
        blurRadius: 1.8 * elev,
        offset: Offset(0, .9 * elev),
      ),
      if (accent != null)
        BoxShadow(
          color: accent!.withValues(alpha: (.16 * elev).clamp(0, 1)),
          blurRadius: 6.0 * elev,
          offset: Offset(0, 2.4 * elev),
        ),
      BoxShadow(
        color: Colors.white.withValues(alpha: (.85 * light).clamp(0, 1)),
        blurRadius: 1.5 * elev,
        offset: Offset(0, -.8 * elev),
      ),
    ];
  }

  Color _resolveBaseColor(bool dark, bool glassEnabled) {
    if (tint != null) return tint!;
    if (accent != null) {
      if (!glassEnabled) return accent!.withValues(alpha: dark ? .16 : .11);
      return dark
          ? Color.alphaBlend(
              accent!.withValues(alpha: .20),
              const Color(0xff2c2c30).withValues(alpha: .84),
            )
          : Color.alphaBlend(
              accent!.withValues(alpha: .10),
              Colors.white.withValues(alpha: .92),
            );
    }
    if (!glassEnabled) {
      return dark
          ? Colors.white.withValues(alpha: .075)
          : Colors.black.withValues(alpha: .048);
    }
    return dark
        ? Colors.white.withValues(alpha: .12)
        : Colors.white.withValues(alpha: .88);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GlassSettings>(
      valueListenable: GlassSettings.current,
      builder: (context, settings, _) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        final light = (settings[GlassParameter.light] / 100).clamp(0.0, 1.0);
        final elev = elevation.clamp(0.0, 2.0);
        final borderRadius = BorderRadius.circular(radius);
        final baseColor = _resolveBaseColor(dark, settings.enabled);
        final content = padding != null
            ? Padding(padding: padding!, child: child)
            : child;

        final body = settings.enabled
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: baseColor,
                  borderRadius: borderRadius,
                  boxShadow: _shadows(dark, light, elev),
                ),
                child: CustomPaint(
                  painter: _RaisedGlassPainter(
                    radius: radius,
                    dark: dark,
                    light: light,
                    elevation: elev,
                    borderWidth: borderWidth,
                    accent: accent,
                  ),
                  child: content,
                ),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: baseColor,
                  borderRadius: borderRadius,
                  border: borderWidth > 0
                      ? Border.all(
                          color: accent != null
                              ? accent!.withValues(alpha: dark ? .26 : .18)
                              : (dark
                                    ? Colors.white.withValues(alpha: .11)
                                    : Colors.black.withValues(alpha: .075)),
                          width: borderWidth,
                        )
                      : null,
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

class _RaisedGlassPainter extends CustomPainter {
  const _RaisedGlassPainter({
    required this.radius,
    required this.dark,
    required this.light,
    required this.elevation,
    required this.borderWidth,
    this.accent,
  });

  final double radius;
  final bool dark;
  final double light;
  final double elevation;
  final double borderWidth;
  final Color? accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final effectiveRadius = math.min(radius, size.shortestSide / 2);
    final shapePath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(effectiveRadius)),
      );

    canvas.save();
    canvas.clipPath(shapePath);

    // 1. Vertical convex dome gradient (bright top catchlight -> subtle bottom shade).
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
              alpha: (light * (dark ? .26 : .92)).clamp(0, 1),
            ),
            Colors.white.withValues(
              alpha: (light * (dark ? .07 : .28)).clamp(0, 1),
            ),
            Colors.transparent,
            Colors.black.withValues(
              alpha: ((dark ? .28 : .08) * elevation).clamp(0, 1),
            ),
          ],
          stops: const [0, .38, .62, 1],
        ).createShader(rect),
    );

    // 2. Curved upper liquid-lens gloss near the top face of the dome.
    final glossRect = Rect.fromLTWH(
      size.width * .12,
      size.height * .05,
      size.width * .76,
      size.height * .44,
    );
    canvas.drawOval(
      glossRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.5),
          radius: 0.9,
          colors: [
            Colors.white.withValues(
              alpha: (light * (dark ? .20 : .62)).clamp(0, 1),
            ),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(glossRect),
    );

    // 3. Inner bevel (inverse of _InsetCapsules: bright top edge, shaded bottom edge).
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect.inflate(16)),
      shapePath,
    );
    void innerBevel(double dy, double sigma, Color color) {
      canvas.drawPath(
        outside.shift(Offset(0, dy)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
      );
    }

    innerBevel(
      1.2,
      0.9,
      Colors.white.withValues(alpha: (light * (dark ? .55 : 1.0)).clamp(0, 1)),
    );
    innerBevel(
      -1.3,
      1.5,
      Colors.black.withValues(
        alpha: ((dark ? .48 : .14) * elevation).clamp(0, 1),
      ),
    );
    // Subtle lower-lip internal refraction bounce.
    innerBevel(
      -0.5,
      0.45,
      (accent ?? Colors.white).withValues(
        alpha: (light * (dark ? .16 : .20)).clamp(0, 1),
      ),
    );

    canvas.restore();

    // 4. Directional specular rim stroke (bright top lip -> deeper lower lip).
    if (borderWidth > 0) {
      final strokeRect = rect.deflate(borderWidth / 2);
      final strokeRadius = math.max(0.0, effectiveRadius - borderWidth / 2);
      final strokeRRect = RRect.fromRectAndRadius(
        strokeRect,
        Radius.circular(strokeRadius),
      );
      final bottomEdgeColor = accent != null
          ? Color.lerp(
              accent!,
              Colors.black,
              dark ? .15 : .25,
            )!.withValues(alpha: dark ? .40 : .28)
          : Colors.black.withValues(alpha: dark ? .38 : .16);
      final midEdgeColor = accent != null
          ? accent!.withValues(alpha: dark ? .28 : .20)
          : (dark
                ? Colors.white.withValues(alpha: .14)
                : Colors.black.withValues(alpha: .08));

      canvas.drawRRect(
        strokeRRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(
                alpha: (light * (dark ? .48 : .95)).clamp(0, 1),
              ),
              midEdgeColor,
              bottomEdgeColor,
            ],
            stops: const [0, .48, 1],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_RaisedGlassPainter old) =>
      radius != old.radius ||
      dark != old.dark ||
      light != old.light ||
      elevation != old.elevation ||
      borderWidth != old.borderWidth ||
      accent != old.accent;
}

/// Unified Apple Liquid Glass alert dialog used everywhere across the app.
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
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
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
            color: scheme.onSurface.withValues(alpha: .88),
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
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .45 : .14),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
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
                                    color: scheme.onSurface,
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

/// Clean Apple inset-grouped surface card for scrolling content sections.
/// Keeps content crisp and avoids glass-on-glass refraction conflicts with
/// interactive glass controls inside.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.margin,
    this.clipBehavior,
    this.color,
    this.elevation,
    this.shape,
    this.radius = 18,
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final bg = color ?? scheme.surfaceContainerLow;
    final borderRadius = shape is RoundedRectangleBorder
        ? (shape as RoundedRectangleBorder).borderRadius
        : BorderRadius.circular(radius);

    final container = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: borderRadius,
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: .08)
              : Colors.black.withValues(alpha: .06),
          width: 0.75,
        ),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .03),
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

/// Unified Apple Liquid Glass button system replacing raw Material buttons.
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final pad = widget.compact
        ? const EdgeInsets.symmetric(horizontal: 13, vertical: 7)
        : const EdgeInsets.symmetric(horizontal: 18, vertical: 10);
    final minHeight = widget.compact ? 34.0 : 40.0;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(widget.radius),
    );

    if (widget._variant == _GlassButtonVariant.ghost) {
      final fg =
          widget.foregroundColor ??
          (enabled
              ? scheme.onSurfaceVariant
              : scheme.onSurfaceVariant.withValues(alpha: .42));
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
          if (states.contains(WidgetState.pressed)) {
            return dark
                ? Colors.white.withValues(alpha: .10)
                : Colors.black.withValues(alpha: .07);
          }
          if (states.contains(WidgetState.hovered)) {
            return dark
                ? Colors.white.withValues(alpha: .06)
                : Colors.black.withValues(alpha: .04);
          }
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
    final red = dark ? const Color(0xffff6961) : const Color(0xffd93025);
    final fgColor =
        widget.foregroundColor ??
        (isPrimary
            ? scheme.actionForeground
            : isDestructive
            ? red
            : scheme.onSurface);
    final pressAccent = isPrimary
        ? scheme.primary
        : isDestructive
        ? red
        : (dark ? Colors.white : Colors.black);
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
      shape: const WidgetStatePropertyAll(StadiumBorder()),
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
          return pressAccent.withValues(
            alpha: isPrimary || isDestructive ? .14 : (dark ? .10 : .07),
          );
        }
        if (states.contains(WidgetState.hovered)) {
          return pressAccent.withValues(
            alpha: isPrimary || isDestructive ? .07 : (dark ? .06 : .04),
          );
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

    final glassSurface = AppGlass(
      clear: true,
      radius: widget.radius,
      capsules: const [],
      child: button,
    );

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
          child: glassSurface,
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
    icon: const Icon(SolarIconsBold.play, size: 16),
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
        radius: 20,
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
