part of 'recommendations.dart';

class _DiscoveryGlassRow extends StatefulWidget {
  const _DiscoveryGlassRow({required this.selected, required this.children});
  final Object? selected;
  final List<Widget> children;

  @override
  State<_DiscoveryGlassRow> createState() => _DiscoveryGlassRowState();
}

class _DiscoveryGlassRowState extends State<_DiscoveryGlassRow>
    with SingleTickerProviderStateMixin {
  final _row = GlobalKey();
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 390),
    value: 1,
  );
  Rect? _from, _to;

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  // Measure in scroll content coordinates so centering does not move the target.
  void _measure(Duration _) {
    if (!mounted) return;
    final selected = widget.selected;
    final item = selected == null
        ? null
        : GlobalObjectKey(selected).currentContext?.findRenderObject()
              as RenderBox?;
    final row = _row.currentContext?.findRenderObject();
    if (item == null || row == null || !item.attached) {
      if (_to != null) setState(() => _to = null);
      return;
    }
    final target =
        item.localToGlobal(Offset.zero, ancestor: row) &
        Size(item.size.width - 8, item.size.height);
    if (target == _to) return;
    final animate =
        _to != null &&
        !MediaQuery.disableAnimationsOf(context) &&
        GlassSettings.current.value.enabled;
    setState(() {
      _from = animate ? _bounds : target;
      _to = target;
    });
    if (animate) {
      _motion.forward(from: 0);
    } else {
      _motion.value = 1;
    }
  }

  Rect get _bounds =>
      Rect.lerp(_from, _to, Curves.easeInOutCubic.transform(_motion.value))!;

  Widget _indicator(BuildContext context, Widget? _) {
    final moving = _bounds;
    final target = _to!;
    final t = _motion.value;
    final bounds = moving.expandToInclude(target);
    final offset = -bounds.topLeft;
    final scale = Curves.easeOut.transform((t * 1.6).clamp(0.0, 1.0));
    return Positioned.fromRect(
      rect: bounds,
      child: IgnorePointer(
        child: AppGlass(
          radius: 28,
          panel: true,
          tint: Theme.of(context).colorScheme.primaryContainer,
          capsules: [
            moving.shift(offset),
            if (scale > .05 && (moving.center - target.center).distance > 1)
              Rect.fromCenter(
                center: target.center + offset,
                width: target.width * scale,
                height: target.height * scale,
              ),
          ],
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    return Stack(
      children: [
        if (_to != null)
          AnimatedBuilder(animation: _motion, builder: _indicator),
        NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            WidgetsBinding.instance.addPostFrameCallback(_measure);
            return false;
          },
          child: SizeChangedLayoutNotifier(
            child: Row(key: _row, children: widget.children),
          ),
        ),
      ],
    );
  }
}
