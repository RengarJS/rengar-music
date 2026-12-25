import 'package:material_ui/material_ui.dart';

/// Rounded colored square badge used for settings items and section headers.
class SettingsIconBadge extends StatelessWidget {
  const SettingsIconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 32,
    this.iconSize = 20,
    this.radius = 8,
  });

  final IconData icon;
  final Color color;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Icon(icon, color: Colors.white, size: iconSize),
  );
}
