import 'dart:ui' show ImageFilter;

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
                      color: color,
                      borderRadius: BorderRadius.circular(radius),
                    ),
                    child: child,
                  );
                }
                final opacity = 1 - settings[GlassParameter.transparency] / 100;
                // Keep text on modal surfaces readable over other text.
                final alpha = panel ? .60 + .40 * opacity : opacity;
                final optics = glass.LiquidGlassSettings(
                  blur: settings[GlassParameter.blur].toDouble(),
                  thickness: settings[GlassParameter.thickness].toDouble(),
                  refractiveIndex: settings[GlassParameter.refraction] / 100,
                  lightIntensity: settings[GlassParameter.light] / 100,
                );
                if (capsules case final shapes?
                    when !isSimulator && ImageFilter.isShaderFilterSupported) {
                  return glass.AdaptiveLiquidGlassLayer(
                    quality: glass.GlassQuality.premium,
                    blendAmount: shapes.length == 2
                        ? (shapes.first.center - shapes.last.center).distance
                              .clamp(0.0, 32.0)
                        : 0,
                    settings: optics.copyWith(
                      glassColor: color.withValues(alpha: alpha),
                    ),
                    child: Stack(
                      children: [
                        for (final rect in shapes)
                          Positioned.fromRect(
                            rect: rect,
                            child: glass.AdaptiveGlass.grouped(
                              quality: glass.GlassQuality.premium,
                              shape: glass.LiquidRoundedSuperellipse(
                                borderRadius: rect.height / 2,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                      ],
                    ),
                  );
                }
                final surface = glass.AdaptiveGlass(
                  // Simulator Metal cannot bind the premium shader's buffers.
                  quality: isSimulator
                      ? glass.GlassQuality.minimal
                      : glass.GlassQuality.premium,
                  shape: glass.LiquidRoundedSuperellipse(borderRadius: radius),
                  settings: optics,
                  child: ColoredBox(
                    color: color.withValues(alpha: clear ? 0 : alpha),
                  ),
                );
                if (capsules case final shapes?) {
                  return ClipPath(
                    clipper: _CapsuleClipper(shapes),
                    child: surface,
                  );
                }
                return surface;
              },
            ),
          ),
        ),
        Material(type: MaterialType.transparency, child: child),
      ],
    );
  }
}

// Simulators and renderers without shader filters need a painted bridge.
class _CapsuleClipper extends CustomClipper<Path> {
  const _CapsuleClipper(this.shapes);
  final List<Rect> shapes;

  @override
  Path getClip(Size size) {
    final path = Path();
    for (final rect in shapes) {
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
    return path;
  }

  @override
  bool shouldReclip(_CapsuleClipper oldClipper) => shapes != oldClipper.shapes;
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
    color: Colors.transparent,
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
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: colors.onPrimaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 12),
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
