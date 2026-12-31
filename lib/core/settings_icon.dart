import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';

/// Soft, low-saturation raised-glass squircle icon container used across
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
    this.elevation = 1.0,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;
  final double radius;
  final bool monochrome;
  final double elevation;

  static Color _softenAccent(Color raw, bool dark) {
    final hsl = HSLColor.fromColor(raw);
    return hsl
        .withSaturation((hsl.saturation * 0.62).clamp(0.18, 0.52))
        .withLightness(dark ? 0.72 : 0.44)
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = (color == null || monochrome)
        ? null
        : _softenAccent(color!, dark);
    final iconColor = accent ?? scheme.onSurface.withValues(alpha: .86);

    return RaisedGlass.icon(
      Icon(icon, color: iconColor, size: iconSize),
      size: size,
      radius: radius,
      accent: accent,
      elevation: elevation,
    );
  }
}
