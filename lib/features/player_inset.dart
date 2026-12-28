import 'package:material_ui/material_ui.dart';

class PlayerInset extends InheritedWidget {
  const PlayerInset({super.key, required this.height, required super.child});

  final double height;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerInset>()?.height ?? 0;

  @override
  bool updateShouldNotify(PlayerInset oldWidget) => height != oldWidget.height;
}

class PlayerScrollEnd extends StatelessWidget {
  const PlayerScrollEnd({super.key});

  @override
  Widget build(BuildContext context) =>
      SliverToBoxAdapter(child: SizedBox(height: PlayerInset.of(context)));
}
