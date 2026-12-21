part of 'recommendations.dart';

class _Skeleton extends StatefulWidget {
  const _Skeleton({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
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
            return _SkeletonColor(
              color: Color.lerp(
                scheme.surfaceContainerHighest,
                scheme.surfaceContainerLow,
                value * .65,
              )!,
              child: child!,
            );
          },
        ),
      ),
    );
  }
}

class _SkeletonColor extends InheritedWidget {
  const _SkeletonColor({required this.color, required super.child});
  final Color color;

  @override
  bool updateShouldNotify(_SkeletonColor oldWidget) => color != oldWidget.color;
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({
    super.key,
    this.width,
    required this.height,
    this.radius = 6,
  });
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: context
          .dependOnInheritedWidgetOfExactType<_SkeletonColor>()!
          .color,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _DiscoverySkeleton extends StatelessWidget {
  const _DiscoverySkeleton({required this.wideLayout});

  final bool wideLayout;

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载发现内容',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SkeletonBlock(width: 132, height: 22),
        const SizedBox(height: 14),
        const SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: NeverScrollableScrollPhysics(),
          child: Row(
            children: [
              _SkeletonBlock(width: 72, height: 32, radius: 10),
              SizedBox(width: 8),
              _SkeletonBlock(width: 92, height: 32, radius: 10),
              SizedBox(width: 8),
              _SkeletonBlock(width: 76, height: 32, radius: 10),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: _discoveryCardHeight(context),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final count =
                  (constraints.maxWidth / (_discoveryCardWidth + 14)).ceil() +
                  1;
              return ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, _) => const SizedBox(
                  width: _discoveryCardWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBlock(
                        key: ValueKey('discovery_playlist_skeleton_cover'),
                        height: _discoveryCardWidth,
                        radius: 14,
                      ),
                      SizedBox(height: 9),
                      _SkeletonBlock(width: 126, height: 14),
                      SizedBox(height: 8),
                      _SkeletonBlock(width: 96, height: 12),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 28),
        const _SkeletonBlock(width: 110, height: 22),
        const SizedBox(height: 14),
        _SkeletonSongRows(count: 4, wideLayout: wideLayout),
      ],
    ),
  );
}

class _PlaylistSongsSkeleton extends StatelessWidget {
  const _PlaylistSongsSkeleton({
    this.showHeader = false,
    this.wideLayout = false,
  });

  final bool showHeader;
  final bool wideLayout;

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载歌单歌曲',
    child: Column(
      children: [
        if (showHeader) ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: _SkeletonBlock(width: 82, height: 20),
          ),
          const SizedBox(height: 12),
        ],
        _SkeletonSongRows(count: showHeader ? 6 : 3, wideLayout: wideLayout),
      ],
    ),
  );
}

class _SkeletonSongRows extends StatelessWidget {
  const _SkeletonSongRows({required this.count, required this.wideLayout});
  final int count;
  final bool wideLayout;

  @override
  Widget build(BuildContext context) {
    final rows = List<Widget>.generate(
      count,
      (index) => SizedBox(
        key: ValueKey('playlist_song_skeleton_row_$index'),
        height: 72,
        child: const Row(
          children: [
            _SkeletonBlock(
              key: ValueKey('playlist_song_skeleton_cover'),
              width: 52,
              height: 52,
              radius: 9,
            ),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: .65,
                    child: _SkeletonBlock(height: 14),
                  ),
                  SizedBox(height: 9),
                  FractionallySizedBox(
                    widthFactor: .4,
                    child: _SkeletonBlock(height: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return wideLayout ? SongListLayout(children: rows) : Column(children: rows);
  }
}
