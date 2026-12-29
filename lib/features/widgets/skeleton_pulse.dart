import 'package:material_ui/material_ui.dart';

Widget artworkFrame(
  BuildContext context,
  Widget child,
  int? frame,
  bool synchronous,
) => frame == null ? const SkeletonPulse() : child;

class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, this.label, this.child});

  final String? label;
  final Widget? child;

  @override
  State<SkeletonPulse> createState() => _PulseState();
}

class _PulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.label,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          child: widget.child,
          builder: (context, child) {
            final value = MediaQuery.disableAnimationsOf(context)
                ? .45
                : _controller.value;
            final color = Color.lerp(
              scheme.surfaceContainerHighest,
              scheme.surfaceContainerLow,
              value * .65,
            )!;
            return child == null
                ? ColoredBox(color: color, child: const SizedBox.expand())
                : SkeletonColor(color: color, child: child);
          },
        ),
      ),
    );
  }
}

class SkeletonColor extends InheritedWidget {
  const SkeletonColor({super.key, required this.color, required super.child});
  final Color color;

  @override
  bool updateShouldNotify(SkeletonColor oldWidget) => color != oldWidget.color;
}
