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

  double get _stretch =>
      math.pow(math.sin(math.pi * _motion.value), 2).toDouble();

  Rect get _bounds {
    final base = Rect.lerp(
      _from,
      _to,
      Curves.easeInOutCubic.transform(_motion.value),
    )!;
    final extra = math.min(
      (_from!.center.dx - _to!.center.dx).abs() * .72,
      base.height * 1.6,
    );
    return Rect.fromCenter(
      center: base.center,
      width: base.width + extra * _stretch,
      height: base.height,
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    return Stack(
      children: [
        if (_to != null)
          AnimatedBuilder(
            animation: _motion,
            child: IgnorePointer(
              child: AppGlass(
                radius: 28,
                panel: true,
                tint: Theme.of(context).colorScheme.primaryContainer,
                child: const SizedBox.expand(),
              ),
            ),
            builder: (context, child) => Positioned.fromRect(
              rect: _bounds,
              child: ClipPath(clipper: _DropletClipper(_stretch), child: child),
            ),
          ),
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

// Pull the two lobes together at the waist, then relax into a capsule.
class _DropletClipper extends CustomClipper<Path> {
  const _DropletClipper(this.stretch);
  final double stretch;

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final x = w / 2, r = math.min(x, h / 2);
    final d = h * .24 * stretch;
    final a = (x - r) * .52;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(r, 0)
      ..cubicTo(r + a, 0, x - a, d, x, d)
      ..cubicTo(x + a, d, w - r - a, 0, w - r, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(w - r, h)
      ..cubicTo(w - r - a, h, x + a, h - d, x, h - d)
      ..cubicTo(x - a, h - d, r + a, h, r, h)
      ..lineTo(0, h)
      ..close();
  }

  @override
  bool shouldReclip(_DropletClipper oldClipper) =>
      oldClipper.stretch != stretch;
}
