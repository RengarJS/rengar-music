import 'package:solar_icons/solar_icons.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/glass_settings.dart';

class AppGlass extends ConsumerWidget {
  const AppGlass({
    super.key,
    required this.child,
    this.radius = 20,
    this.tint,
    this.panel = false,
    this.clear = false,
    this.capsules,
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

  final List<Rect>? capsules;
  final Widget child;
  final double radius;
  final Color? tint;
  final bool panel, clear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSimulator = ref.watch(deviceInfoProvider).isSimulator;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: GlassSettings.current,
              builder: (context, settings, child) {
                final color = tint ?? Theme.of(context).colorScheme.surface;
                if (!settings.enabled) {
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: capsules == null ? color : null,
                      border: capsules == null
                          ? null
                          : Border.all(
                              color: Theme.of(context).colorScheme.outline,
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
                      Theme.of(context).brightness == Brightness.dark,
                      settings[GlassParameter.light] / 100,
                    ),
                  );
                }
                final opacity = 1 - settings[GlassParameter.transparency] / 100;
                // Keep text on modal surfaces readable over other text.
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
                return glass.AdaptiveGlass(
                  // Simulator Metal cannot bind the premium shader's buffers.
                  quality: isSimulator
                      ? glass.GlassQuality.minimal
                      : glass.GlassQuality.premium,
                  shape: glass.LiquidRoundedSuperellipse(borderRadius: radius),
                  settings: optics,
                  child: ColoredBox(color: color.withValues(alpha: alpha)),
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

  final Icon icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double diameter;
  final Size target;

  static ButtonStyle style(BuildContext context, double diameter) {
    final primary = Theme.of(context).colorScheme.primary;
    return ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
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
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      customBorder: border,
      mouseCursor: SystemMouseCursors.click,
      hoverColor: selected ? Colors.transparent : null,
      splashColor: primary.withValues(alpha: .12),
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
    // Blur the surrounding surface into the cutout, leaving its center transparent.
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect((Offset.zero & size).inflate(16)),
      path,
    );
    canvas.save();
    canvas.clipPath(path);
    void inset(double dy, double sigma, Color color) {
      canvas.drawPath(
        outside.shift(Offset(0, dy)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
      );
    }

    inset(2, 3, Colors.black.withValues(alpha: dark ? .85 : .26));
    inset(.8, .75, Colors.black.withValues(alpha: dark ? .65 : .16));
    inset(-1.3, 1, Colors.white.withValues(alpha: light * (dark ? .55 : 1)));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InsetCapsules old) =>
      shapes != old.shapes || dark != old.dark || light != old.light;
}

// Keep Material's title, content, actions and accessibility layout.
class GlassAlertDialog extends AlertDialog {
  const GlassAlertDialog({
    super.key,
    super.title,
    super.content,
    super.actions,
    super.contentPadding,
    super.insetPadding,
    super.scrollable,
  });

  @override
  Widget build(BuildContext context) {
    final dialog = super.build(context);
    if (dialog is! Dialog || dialog.child == null) return dialog;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: dialog.insetPadding,
      semanticsRole: dialog.semanticsRole,
      child: AppGlass(radius: 28, panel: true, child: dialog.child!),
    );
  }
}

class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.margin,
    this.clipBehavior,
    this.color,
    this.elevation,
    this.shape,
  });
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final Clip? clipBehavior;
  final Color? color;
  final double? elevation;
  final ShapeBorder? shape;
  @override
  Widget build(BuildContext context) => Card(
    margin: margin,
    clipBehavior: clipBehavior ?? Clip.antiAlias,
    color: color ?? CardTheme.of(context).color,
    elevation: elevation ?? 0,
    shape: shape,
    child: AppGlass(
      panel: true,
      tint: color ?? CardTheme.of(context).color,
      child: child,
    ),
  );
}

class GlassPlayAllButton extends StatelessWidget {
  const GlassPlayAllButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppGlass(
      radius: 24,
      tint: colors.primaryContainer,
      panel: true,
      child: FilledButton.icon(
        style: ButtonStyle(
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          foregroundColor: WidgetStatePropertyAll(colors.onPrimaryContainer),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12),
          ),
        ),
        onPressed: onPressed,
        icon: const Icon(SolarIconsBold.play, size: 18),
        label: const Text('播放全部'),
      ),
    );
  }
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
            style: DefaultTextStyle.of(context).style
                .copyWith(color: colors.onInverseSurface),
            child: content,
          ),
        ),
      );
    },
  ),
);
