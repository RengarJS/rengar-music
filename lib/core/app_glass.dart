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
  });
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
                return glass.AdaptiveGlass(
                  // Simulator Metal cannot bind the premium shader's buffers.
                  quality: isSimulator
                      ? glass.GlassQuality.minimal
                      : glass.GlassQuality.premium,
                  shape: glass.LiquidRoundedSuperellipse(borderRadius: radius),
                  settings: glass.LiquidGlassSettings(
                    blur: settings[GlassParameter.blur].toDouble(),
                    thickness: settings[GlassParameter.thickness].toDouble(),
                    refractiveIndex: settings[GlassParameter.refraction] / 100,
                    lightIntensity: settings[GlassParameter.light] / 100,
                  ),
                  child: ColoredBox(
                    color: color.withValues(alpha: clear ? 0 : alpha),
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
