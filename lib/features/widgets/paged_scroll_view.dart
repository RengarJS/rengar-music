import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

class PagedScrollView extends StatefulWidget {
  const PagedScrollView({
    super.key,
    required this.slivers,
    required this.onLoadMore,
    required this.loading,
    required this.failed,
    this.onRefresh,
    this.controller,
  });

  final List<Widget> slivers;
  final Future<void> Function()? onRefresh, onLoadMore;
  final bool loading, failed;
  final ScrollController? controller;

  @override
  State<PagedScrollView> createState() => _PagedScrollViewState();
}

class _PagedScrollViewState extends State<PagedScrollView> {
  final _controller = ScrollController();
  bool _pending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load({bool retry = false}) async {
    final load = widget.onLoadMore;
    if (_pending ||
        load == null ||
        widget.loading ||
        (widget.failed && !retry)) {
      return;
    }
    _pending = true;
    try {
      await load();
    } finally {
      _pending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller ?? _controller;
    final refresh = widget.onRefresh;
    if (widget.onLoadMore != null && !widget.loading && !widget.failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            controller.hasClients &&
            controller.position.extentAfter < 200) {
          _load();
        }
      });
    }
    final scroll = NotificationListener<ScrollNotification>(
      onNotification: (event) {
        if (event.depth == 0 &&
            event.metrics.extentAfter < 200 &&
            ((event is ScrollUpdateNotification &&
                    (event.scrollDelta ?? 0) > 0) ||
                (event is OverscrollNotification && event.overscroll > 0))) {
          _load();
        }
        return false;
      },
      child: CustomScrollView(
        controller: controller,
        physics: refresh == null
            ? const AlwaysScrollableScrollPhysics()
            : const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
        slivers: [
          ...widget.slivers,
          if (widget.onLoadMore != null && (widget.loading || widget.failed))
            SliverToBoxAdapter(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: widget.loading
                        ? const SizedBox.square(
                            dimension: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : RetryRefreshButton(
                            onPressed: () => _load(retry: true),
                            tooltip: '重新加载',
                          ),
                  ),
                ),
              ),
            ),
          const PlayerScrollEnd(),
        ],
      ),
    );
    return refresh == null
        ? scroll
        : RefreshIndicator(onRefresh: refresh, child: scroll);
  }
}
