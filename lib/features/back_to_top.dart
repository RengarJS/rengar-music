import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:solar_icons/solar_icons.dart';

/// Adds a return-to-top action for the primary vertical scrollable in a page.
class BackToTop extends StatefulWidget {
  const BackToTop({super.key, required this.child});

  final Widget child;

  @override
  State<BackToTop> createState() => _BackToTopState();
}

class _BackToTopState extends State<BackToTop> {
  static const _threshold = 400.0;
  ScrollPosition? _position;
  bool _visible = false;
  bool _returning = false;
  bool _updateScheduled = false;
  bool _nextVisible = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axisDirection != AxisDirection.down) {
      return false;
    }
    final scrollContext = notification.context;
    final scrollable = scrollContext == null
        ? null
        : Scrollable.maybeOf(scrollContext);
    if (scrollable == null) return false;
    _position = scrollable.position;
    _scheduleVisibility(
      !_returning &&
          notification.metrics.pixels - notification.metrics.minScrollExtent >
              _threshold,
    );
    return false;
  }

  void _scheduleVisibility(bool visible) {
    _nextVisible = visible;
    if (_updateScheduled) return;
    _updateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateScheduled = false;
      if (mounted && _visible != _nextVisible) {
        setState(() => _visible = _nextVisible);
      }
    });
  }

  Future<void> _scrollToTop() async {
    final position = _position;
    if (position == null) return;
    setState(() {
      _returning = true;
      _visible = false;
      _nextVisible = false;
    });
    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(position.minScrollExtent);
      } else {
        await position.animateTo(
          position.minScrollExtent,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      if (mounted) {
        _returning = false;
        _scheduleVisibility(
          position.pixels - position.minScrollExtent > _threshold,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned(
            right: 20,
            bottom: 20 + PlayerInset.of(context),
            child: IgnorePointer(
              ignoring: !_visible,
              child: AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: SizedBox.square(
                  dimension: 48,
                  child: Tooltip(
                    message: '回到顶部',
                    child: Material(
                      color: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: InkWell(
                        customBorder: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onTap: _scrollToTop,
                        child: Center(
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: .2),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Icon(
                              SolarIconsOutline.arrowUp,
                              size: 20,
                              color: colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
