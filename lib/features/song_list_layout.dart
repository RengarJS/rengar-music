import 'package:material_ui/material_ui.dart';

/// Keeps song order across rows and falls back to one column in narrow windows.
class SongListLayout extends StatelessWidget {
  const SongListLayout({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 760) {
        return Column(children: children);
      }
      const spacing = 8.0;
      final columns = ((constraints.maxWidth + spacing) / 380).floor();
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}
