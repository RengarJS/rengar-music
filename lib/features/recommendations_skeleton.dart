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

// The invisible reference uses the same controls as the loaded UI, so text
// scaling and Material's minimum tap targets produce matching section heights.
class _SkeletonSizeReference extends StatelessWidget {
  const _SkeletonSizeReference({required this.reference, required this.child});

  final Widget reference;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ExcludeSemantics(
        child: IgnorePointer(child: Opacity(opacity: 0, child: reference)),
      ),
      Positioned.fill(child: child),
    ],
  );
}

class _SectionHeaderSkeleton extends StatelessWidget {
  const _SectionHeaderSkeleton({
    this.showAction = false,
    this.showSongCount = false,
  });

  final bool showAction;
  final bool showSongCount;

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载标题',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 22),
          child: _SkeletonSizeReference(
            reference: Row(
              children: [
                const Expanded(
                  child: Text(
                    ' ',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
                if (showAction)
                  TextButton(onPressed: () {}, child: const Text('查看全部 ›')),
                if (showSongCount)
                  IconButton.filledTonal(
                    onPressed: () {},
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
              ],
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _SkeletonBlock(width: 120, height: 20),
                  ),
                ),
                if (showAction) const _SkeletonBlock(width: 70, height: 16),
                if (showSongCount)
                  const _SkeletonBlock(width: 40, height: 40, radius: 20),
              ],
            ),
          ),
        ),
        if (showSongCount) ...[
          const SizedBox(height: 6),
          const _SkeletonSizeReference(
            reference: Text(' ', style: TextStyle(fontSize: 13)),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _SkeletonBlock(width: 64, height: 12),
            ),
          ),
        ],
      ],
    ),
  );
}

class _CategoryChipsSkeleton extends StatelessWidget {
  const _CategoryChipsSkeleton();

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载分类',
    child: _SkeletonSizeReference(
      reference: Row(
        children: [
          const Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 19, vertical: 10),
                child: Text(' ', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ),
      child: const SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: NeverScrollableScrollPhysics(),
        child: Row(
          children: [
            _SkeletonBlock(width: 76, height: 40, radius: 20),
            SizedBox(width: 8),
            _SkeletonBlock(width: 88, height: 40, radius: 20),
            SizedBox(width: 8),
            _SkeletonBlock(width: 76, height: 40, radius: 20),
          ],
        ),
      ),
    ),
  );
}

class _PlaylistGridSkeletonCard extends StatelessWidget {
  const _PlaylistGridSkeletonCard();

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载更多歌单',
    child: LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SkeletonBlock(height: constraints.maxWidth, radius: 14),
          const SizedBox(height: 9),
          const FractionallySizedBox(
            widthFactor: .8,
            child: _SkeletonBlock(height: 13),
          ),
          const SizedBox(height: 7),
          const FractionallySizedBox(
            widthFactor: .55,
            child: _SkeletonBlock(height: 12),
          ),
        ],
      ),
    ),
  );
}

class _PlaylistSkeleton extends StatelessWidget {
  const _PlaylistSkeleton();

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载歌单',
    child: SizedBox(
      height: 190 + MediaQuery.textScalerOf(context).scale(42),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(right: 22),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) => const SizedBox(
          width: 152,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SkeletonBlock(
                key: ValueKey('discovery_playlist_skeleton_cover'),
                width: 152,
                height: 152,
                radius: 14,
              ),
              SizedBox(height: 9),
              _SkeletonBlock(width: 132, height: 13),
              SizedBox(height: 7),
              _SkeletonBlock(width: 92, height: 12),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ChartChipsSkeleton extends StatelessWidget {
  const _ChartChipsSkeleton();

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载榜单',
    child: _SkeletonSizeReference(
      reference: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ChoiceChip(
                label: const Text(' '),
                selected: true,
                onSelected: (_) {},
              ),
            ),
          ),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ),
      child: const SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: NeverScrollableScrollPhysics(),
        child: Row(
          children: [
            _SkeletonBlock(width: 88, height: 40, radius: 12),
            SizedBox(width: 8),
            _SkeletonBlock(width: 100, height: 40, radius: 12),
            SizedBox(width: 8),
            _SkeletonBlock(width: 88, height: 40, radius: 12),
          ],
        ),
      ),
    ),
  );
}

class _ChartSongsSkeleton extends StatelessWidget {
  const _ChartSongsSkeleton();

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载榜单歌曲',
    child: Padding(
      padding: const EdgeInsets.only(right: 22),
      child: Column(
        children: List.generate(
          4,
          (index) => const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: _SkeletonBlock(
              key: ValueKey('discovery_chart_skeleton_cover'),
              width: 54,
              height: 54,
              radius: 9,
            ),
            minTileHeight: 72,
            title: _SkeletonSizeReference(
              reference: SongDetails(
                song: Song(id: '', title: ' ', artist: ' ', source: 'fixture'),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBlock(width: 140, height: 14),
                  SizedBox(height: 9),
                  _SkeletonBlock(width: 90, height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _PlaylistSongsSkeleton extends StatelessWidget {
  const _PlaylistSongsSkeleton({this.showHeader = false});

  final bool showHeader;

  @override
  Widget build(BuildContext context) => _Skeleton(
    label: '正在加载歌单歌曲',
    child: Column(
      children: [
        if (showHeader) ...[
          const Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _SkeletonBlock(width: 82, height: 20),
                ),
              ),
              _SkeletonBlock(width: 116, height: 48, radius: 24),
            ],
          ),
          const SizedBox(height: 12),
        ],
        ...List.generate(
          showHeader ? 6 : 3,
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
        ),
      ],
    ),
  );
}
