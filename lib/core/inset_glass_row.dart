import 'package:flutter/rendering.dart' show RenderFlex;
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/glass_settings.dart';

/// A row with an inset, merging selection indicator. Pass -1 for no selection.

class InsetGlassRow extends StatefulWidget {
  const InsetGlassRow({
    super.key,
    required this.selectedIndex,
    this.spacing = 8,
    required this.children,
  });
  final int selectedIndex;
  final double spacing;
  final List<Widget> children;

  @override
  State<InsetGlassRow> createState() => _InsetGlassRowState();
}

class _InsetGlassRowState extends State<InsetGlassRow>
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
    final row = _row.currentContext?.findRenderObject() as RenderFlex?;
    final index = widget.selectedIndex;
    if (row == null || !row.attached || index < 0 || index >= row.childCount) {
      if (_to != null) setState(() => _to = null);
      return;
    }
    final item = row.getChildrenAsList()[index];
    final target = item.localToGlobal(Offset.zero, ancestor: row) & item.size;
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
          clear: true,
          luminous: true,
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
            child: Row(
              key: _row,
              spacing: widget.spacing,
              children: widget.children,
            ),
          ),
        ),
      ],
    );
  }
}
