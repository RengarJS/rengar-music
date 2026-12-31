import 'package:material_ui/material_ui.dart';

/// Soft, low-saturation frosted-glass squircle icon container used across
/// settings, playlists, and profile entry rows (replaces loud flat squares
/// and Material CircleAvatars).
class SettingsIconBadge extends StatelessWidget {
  const SettingsIconBadge({
    super.key,
    required this.icon,
    this.color,
    this.size = 34,
    this.iconSize = 18,
    this.radius = 10,
    this.monochrome = false,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;
  final double radius;
  final bool monochrome;

  static Color _softenAccent(Color raw, bool dark) {
    final hsl = HSLColor.fromColor(raw);
    return hsl
        .withSaturation((hsl.saturation * 0.62).clamp(0.18, 0.52))
        .withLightness(dark ? 0.72 : 0.44)
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = (color == null || monochrome)
        ? null
        : _softenAccent(color!, dark);

    final bgColor = accent != null
        ? accent.withValues(alpha: dark ? .16 : .11)
        : (dark
              ? Colors.white.withValues(alpha: .075)
              : Colors.black.withValues(alpha: .048));
    final borderColor = accent != null
        ? accent.withValues(alpha: dark ? .26 : .18)
        : (dark
              ? Colors.white.withValues(alpha: .11)
              : Colors.black.withValues(alpha: .075));
    final iconColor = accent ?? scheme.onSurface.withValues(alpha: .86);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bgColor,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: dark ? .08 : .52),
            Colors.transparent,
          ],
          stops: const [0, .65],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      child: Center(child: Icon(icon, color: iconColor, size: iconSize)),
    );
  }
}
