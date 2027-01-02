import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';

/// Apple-style solid colored squircle icon badge with crisp white glyph and
/// soft elevation shadow, falling back to neutral raised glass when monochrome.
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final solidColor = (color == null || monochrome) ? null : color;
    final iconColor = solidColor != null
        ? Colors.white
        : scheme.onSurface.withValues(alpha: .86);

    return RaisedGlass.icon(
      Icon(icon, color: iconColor, size: iconSize),
      size: size,
      radius: radius,
      tint: solidColor,
      elevation: elevation,
      borderWidth: solidColor != null ? 0.6 : 0.85,
    );
  }
}
