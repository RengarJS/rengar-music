import 'package:rengar_music/core/app_errors.dart';

import 'dart:math' as math;
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/features/collapsing_title_app_bar.dart';
import 'package:rengar_music/features/app_bar_back_button.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/mouse_draggable_scroll.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';

part 'recommendations_skeleton.dart';

const _platformNames = {
  'tx': 'QQ音乐',
  'wy': '网易云音乐',
  'kg': '酷狗音乐',
  'kw': '酷我音乐',
  'mg': '咪咕音乐',
  'qs': '汽水音乐',
};

String? _platformId(Map<String, dynamic> ref) {
  final id = ref['providerId'];
  return id is String && _platformNames.containsKey(id) ? id : null;
}

String _playlistSubtitle(PlaylistEntry playlist, String? platformId) {
  final name = _platformNames[platformId];
  if (name == null) return playlist.subtitle;
  if (playlist.subtitle == name) return '';
  final suffix = ' · $name';
  return playlist.subtitle.endsWith(suffix)
      ? playlist.subtitle.substring(0, playlist.subtitle.length - suffix.length)
      : playlist.subtitle;
}

Widget _playlistPlatformBadge(String id) => Semantics(
  label: _platformNames[id],
  child: PlatformIcon(id: id, size: 18),
);

class _FrostedDiscoveryMenu extends StatelessWidget {
  const _FrostedDiscoveryMenu({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(12),
        color:
            (Theme.of(context).popupMenuTheme.color ??
                    Theme.of(context).colorScheme.surfaceContainerHigh)
                .withValues(alpha: .78),
        child: child,
      ),
    ),
  );
}

class Recommendations extends StatefulWidget {
  const Recommendations({
    super.key,
    required this.music,
    required this.categoryMenu,
    required this.chartMenu,
    this.searchActive = false,
    this.searchBar,
    this.searchBarBuilder,
    this.leftPadding = 22,
    this.wideLayout = false,
  });
  final MusicController music;
  final MenuController categoryMenu;
  final MenuController chartMenu;
  final bool searchActive;
  final Widget? searchBar;
  final Widget Function(ValueChanged<String> onPlatformSelected)?
  searchBarBuilder;
  final double leftPadding;
  final bool wideLayout;

  @override
  State<Recommendations> createState() => _RecommendationsState();
}

class _RecommendationsState extends State<Recommendations> {
  String? providerId, sourceId, cursor, chartCursor, chartTitle;
  List<Map<String, dynamic>> categories = [];
  List<Map<String, dynamic>> charts = [];
  Map<String, dynamic>? selected;
  Map<String, dynamic>? selectedChart;
  List<PlaylistEntry> playlists = [];
  List<Song> chartSongs = [];
  bool loading = false,
      categoriesLoading = false,
      chartLoading = false,
      chartSongsLoading = false;
  final Object playlistHeroScope = Object();
  final ScrollController categoryScrollController = ScrollController();
  final ScrollController chartScrollController = ScrollController();
  bool categoriesExpanded = false, chartsExpanded = false;
  String? error, chartError;
  int providerGeneration = 0, listGeneration = 0, chartGeneration = 0;

  MenuController get categoryMenu => widget.categoryMenu;
  MenuController get chartMenu => widget.chartMenu;

  @override
  void initState() {
    super.initState();
    widget.music.addListener(syncSelection);
    syncSelection();
  }

  @override
  void didUpdateWidget(covariant Recommendations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.music != widget.music) {
      oldWidget.music.removeListener(syncSelection);
      widget.music.addListener(syncSelection);
      sourceId = null;
      providerId = null;
      syncSelection();
    }
  }

  @override
  void dispose() {
    widget.music.removeListener(syncSelection);
    categoryScrollController.dispose();
    chartScrollController.dispose();
    providerGeneration++;
    listGeneration++;
    chartGeneration++;
    super.dispose();
  }

  void syncSelection() {
    final active = widget.music.selectedSource;
    final selectedId = widget.music.selectedProvider;
    if (sourceId == active?.id && providerId == selectedId) return;
    if (categoryMenu.isOpen) categoryMenu.close();
    if (chartMenu.isOpen) chartMenu.close();
    sourceId = active?.id;
    providerId = selectedId;
    providerGeneration++;
    listGeneration++;
    chartGeneration++;
    setState(() {
      loading = false;
      categoriesLoading = false;
      chartLoading = false;
      chartSongsLoading = false;
      error = null;
      chartError = null;
      playlists = [];
      charts = [];
      chartSongs = [];
      categories = [];
      selected = null;
      selectedChart = null;
      cursor = null;
      chartCursor = null;
      chartTitle = null;
    });
    if (active != null &&
        selectedId != null &&
        widget.music.recommendationProviders.any((p) => p.id == selectedId)) {
      unawaited(loadProvider(selectedId));
    }
  }

  Future<void> loadProvider(String id, {bool forceRefresh = false}) async {
    if (forceRefresh) widget.music.clearRecommendationCache();
    if (categoryMenu.isOpen) categoryMenu.close();
    if (chartMenu.isOpen) chartMenu.close();
    final ticket = ++providerGeneration;
    ++listGeneration;
    ++chartGeneration;
    setState(() {
      providerId = id;
      loading = true;
      categoriesLoading = true;
      chartLoading = true;
      chartSongsLoading = false;
      error = null;
      chartError = null;
      categories = [];
      selected = null;
      selectedChart = null;
      playlists = [];
      chartSongs = [];
      charts = [];
      chartTitle = null;
      chartCursor = null;
      cursor = null;
    });
    final hot = <String, dynamic>{
      'title': '热门',
      'ref': {
        'pluginId': widget.music.sources
            .where((s) => s.id == sourceId)
            .first
            .pluginId,
        'providerId': id,
        'kind': 'playlist-category',
        'id': '全部',
        'scope': 'provider',
        'data': {'sortId': 'hot', 'limit': 30},
      },
    };
    setState(() => categories = [hot]);
    await Future.wait([
      loadCategory(hot),
      loadCharts(id, ticket),
      loadCategories(id, ticket, hot),
    ]);
  }

  void selectProvider(String id) {
    final music = widget.music;
    if (!music.searchProviders.any((provider) => provider.id == id)) return;
    if (id == music.selectedProvider) {
      if (music.selectedSource != null &&
          music.recommendationProviders.any((provider) => provider.id == id)) {
        unawaited(loadProvider(id, forceRefresh: true));
      }
      return;
    }
    music.clearRecommendationCache();
    unawaited(music.selectProvider(id));
  }

  Future<void> loadCategories(
    String id,
    int ticket,
    Map<String, dynamic> hot,
  ) async {
    try {
      final items = await widget.music.recommendationCategories(id);
      if (!mounted || ticket != providerGeneration) return;
      final valid = items
          .where((item) => item['ref'] is Map && item['title'] is String)
          .toList();
      setState(() {
        categoriesLoading = false;
        categories = [
          hot,
          ...valid
              .where((item) => (item['ref'] as Map)['id'] != 'hot')
              .map(
                (item) => {
                  ...item,
                  'ref': {
                    ...Map<String, dynamic>.from(item['ref'] as Map),
                    'scope': (item['ref'] as Map)['scope'] ?? 'provider',
                    'data': {
                      'sortId': 'hot',
                      'limit': 30,
                      if ((item['ref'] as Map)['data'] is Map)
                        ...Map<String, dynamic>.from(
                          (item['ref'] as Map)['data'] as Map,
                        ),
                    },
                  },
                },
              ),
        ];
      });
    } catch (_) {
      // The default list can still load when categories fail.
      if (mounted && ticket == providerGeneration) {
        setState(() => categoriesLoading = false);
      }
    }
  }

  Future<void> loadCharts(String id, int ticket) async {
    try {
      final result = await widget.music.recommendationCharts(id);
      if (!mounted || ticket != providerGeneration) return;
      setState(() {
        charts = result;
        chartLoading = false;
      });
      if (result.isNotEmpty && selectedChart == null) {
        await selectChart(result.first);
      }
    } catch (failure) {
      if (mounted && ticket == providerGeneration) {
        setState(() {
          chartLoading = false;
          chartError = failure is CeruPluginException ? '' : '暂时无法加载榜单';
          AppErrors.report(failure, fallback: '暂时无法加载榜单');
        });
      }
    }
  }

  Future<void> selectChart(
    Map<String, dynamic> chart, {
    bool more = false,
  }) async {
    final ticket = ++chartGeneration;
    final provider = providerId!;
    setState(() {
      chartTitle = chart['title'] as String;
      selectedChart = chart;
      if (!more) {
        chartSongs = [];
        chartCursor = null;
      }
      chartSongsLoading = true;
      chartError = null;
    });
    try {
      final (songs, nextCursor) = await widget.music.recommendationChartSongs(
        provider,
        Map<String, dynamic>.from(chart['ref'] as Map),
        cursor: more ? chartCursor : null,
      );
      if (!mounted || ticket != chartGeneration) return;
      setState(() {
        chartSongs = more ? [...chartSongs, ...songs] : songs;
        chartCursor = nextCursor;
        chartSongsLoading = false;
      });
    } catch (failure) {
      if (!mounted || ticket != chartGeneration) return;
      setState(() {
        chartSongsLoading = false;
        chartError = failure is CeruPluginException ? '' : '暂时无法加载榜单歌曲';
        AppErrors.report(failure, fallback: '暂时无法加载榜单歌曲');
      });
    }
  }

  Future<void> loadCategory(Map<String, dynamic> category) async {
    final ticket = ++listGeneration;
    setState(() {
      selected = category;
      loading = true;
      error = null;
      playlists = [];
      cursor = null;
    });
    try {
      final (items, nextCursor) = await widget.music.recommendationPlaylists(
        providerId!,
        Map<String, dynamic>.from(category['ref'] as Map),
        cursor: '1',
      );
      if (!mounted || ticket != listGeneration) return;
      setState(() {
        playlists = items;
        cursor = nextCursor;
        loading = false;
      });
    } catch (failure) {
      if (mounted && ticket == listGeneration) {
        setState(() {
          loading = false;
          error = failure is CeruPluginException ? '' : '加载歌单失败，请检查网络后重试';
          AppErrors.report(failure, fallback: '加载歌单失败，请检查网络后重试');
        });
      }
    }
  }

  void revealCategory(Map<String, dynamic> category) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(selected, category) ||
          !categoryScrollController.hasClients) {
        return;
      }
      final item = GlobalObjectKey(category).currentContext?.findRenderObject();
      if (item == null || !item.attached) return;
      categoryScrollController.position.ensureVisible(
        item,
        alignment: .5,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
    });
  }

  Widget chartChip(Map<String, dynamic> chart) {
    final title = chart['title'] as String;
    final ref = chart['ref'];
    final id = providerId == 'mix' && ref is Map
        ? _platformId(Map<String, dynamic>.from(ref))
        : null;
    final prefix = id == null ? null : '${_platformNames[id]} · ';
    final showPlatform = prefix != null && title.startsWith(prefix);
    return ChoiceChip(
      label: showPlatform
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: _platformNames[id],
                  child: PlatformIcon(id: id, size: 18),
                ),
                const SizedBox(width: 2),
                Text(title.substring(prefix.length)),
              ],
            )
          : Text(title),
      selected: identical(selectedChart, chart),
      onSelected: (_) {
        if (chartMenu.isOpen) chartMenu.close();
        selectChart(chart);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !identical(selectedChart, chart) ||
              !chartScrollController.hasClients) {
            return;
          }
          final item = GlobalObjectKey(chart).currentContext
              ?.findRenderObject();
          if (item == null || !item.attached) return;
          chartScrollController.position.ensureVisible(
            item,
            alignment: .5,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
          );
        });
      },
    );
  }

  Widget chartHeading(String fallback) {
    const style = TextStyle(fontSize: 22, fontWeight: FontWeight.w800);
    final chart = selectedChart;
    final ref = chart?['ref'];
    final id = providerId == 'mix' && ref is Map
        ? _platformId(Map<String, dynamic>.from(ref))
        : null;
    final prefix = id == null ? null : '${_platformNames[id]} · ';
    if (prefix == null || !fallback.startsWith(prefix)) {
      return Text(fallback, style: style);
    }
    return Row(
      children: [
        Semantics(
          label: _platformNames[id],
          child: PlatformIcon(id: id),
        ),
        const SizedBox(width: 4),
        Expanded(child: Text(fallback.substring(prefix.length), style: style)),
      ],
    );
  }

  Widget categoryChip(Map<String, dynamic> category, ColorScheme scheme) {
    final isSelected = identical(selected, category);
    return Material(
      color: isSelected
          ? scheme.primary
          : scheme.surfaceContainerHighest.withValues(alpha: .65),
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: () {
          if (categoryMenu.isOpen) categoryMenu.close();
          loadCategory(category);
          revealCategory(category);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 10),
          child: Text(
            '${category['title']}',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: isSelected ? scheme.onPrimary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.searchActive) return const SizedBox.shrink();

    final music = widget.music;
    final active = music.selectedSource;
    final scheme = Theme.of(context).colorScheme;
    final currentProvider = music.searchProviders
        .where((provider) => provider.id == music.selectedProvider)
        .firstOrNull;
    final available =
        active != null &&
        providerId != null &&
        music.recommendationProviders.any(
          (provider) => provider.id == providerId,
        );
    return RefreshIndicator(
      onRefresh: () async {
        if (available) await loadProvider(providerId!, forceRefresh: true);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 &&
              _scrollingTowardEnd(notification) &&
              notification.metrics.extentAfter < 200 &&
              chartCursor != null &&
              selectedChart != null &&
              !chartSongsLoading) {
            unawaited(selectChart(selectedChart!, more: true));
          }
          return false;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            const rightInset = 0.0;
            final twoColumns =
                widget.wideLayout &&
                constraints.maxWidth - widget.leftPadding - rightInset >= 760;
            return CustomScrollView(
              physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    widget.leftPadding,
                    16,
                    rightInset,
                    36,
                  ),
                  sliver: SliverList.list(
                    children: [
                      if (widget.searchBar != null ||
                          widget.searchBarBuilder != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child:
                              widget.searchBarBuilder?.call(selectProvider) ??
                              widget.searchBar!,
                        ),
                      const SizedBox(height: 27),
                      if (categoriesLoading) ...[
                        const _CategoryChipsSkeleton(),
                        const SizedBox(height: 27),
                      ] else if (categories.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child: LayoutBuilder(
                            builder: (context, constraints) => MenuAnchor(
                              controller: categoryMenu,
                              animated: true,
                              onAnimationStatusChanged: (status) => setState(
                                () => categoriesExpanded =
                                    status.isForwardOrCompleted,
                              ),
                              style: MenuStyle(
                                alignment: Alignment.bottomLeft,
                                padding: const WidgetStatePropertyAll(
                                  EdgeInsets.zero,
                                ),
                                backgroundColor: const WidgetStatePropertyAll(
                                  Colors.transparent,
                                ),
                                surfaceTintColor: const WidgetStatePropertyAll(
                                  Colors.transparent,
                                ),
                              ),
                              menuChildren: [
                                _FrostedDiscoveryMenu(
                                  width: constraints.maxWidth,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxHeight: 240,
                                    ),
                                    child: SingleChildScrollView(
                                      primary: false,
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: categories
                                            .map(
                                              (category) => categoryChip(
                                                category,
                                                scheme,
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              builder: (context, controller, child) => Row(
                                children: [
                                  Expanded(
                                    child: Stack(
                                      children: [
                                        MouseDraggableScroll(
                                          child: SingleChildScrollView(
                                            controller:
                                                categoryScrollController,
                                            scrollDirection: Axis.horizontal,
                                            child: Row(
                                              children: categories
                                                  .map(
                                                    (category) => Padding(
                                                      key: GlobalObjectKey(
                                                        category,
                                                      ),
                                                      padding:
                                                          const EdgeInsets.only(
                                                            right: 8,
                                                          ),
                                                      child: categoryChip(
                                                        category,
                                                        scheme,
                                                      ),
                                                    ),
                                                  )
                                                  .toList(),
                                            ),
                                          ),
                                        ),
                                        Positioned.fill(
                                          left: null,
                                          child: IgnorePointer(
                                            child: Container(
                                              width: 14,
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: [
                                                    scheme.shadow.withValues(
                                                      alpha: 0,
                                                    ),
                                                    scheme.shadow.withValues(
                                                      alpha: .12,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: categoriesExpanded
                                        ? '收起分类'
                                        : '更多分类',
                                    onPressed: () => categoriesExpanded
                                        ? controller.close()
                                        : controller.open(),
                                    icon: Icon(
                                      categoriesExpanded
                                          ? Icons.keyboard_arrow_up
                                          : Icons.keyboard_arrow_down,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 27),
                      ],
                      if (!available)
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child: active == null
                              ? const Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _DiscoveryEmptyState(),
                                    SizedBox(height: 28),
                                    _DiscoveryMoodSection(),
                                  ],
                                )
                              : _status(
                                  context,
                                  Icons.extension_outlined,
                                  '当前平台暂无歌单能力',
                                  '请通过搜索栏切换平台，或导入支持歌单的插件。',
                                ),
                        )
                      else ...[
                        if (loading && playlists.isEmpty)
                          const _SectionHeaderSkeleton(showAction: true)
                        else
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    selected == null ||
                                            selected!['title'] == '推荐'
                                        ? '推荐歌单'
                                        : '${selected!['title']}歌单',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed:
                                      selected == null ||
                                          playlists.isEmpty ||
                                          loading
                                      ? null
                                      : () => Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                _CategoryPlaylistsPage(
                                                  music: music,
                                                  providerId: providerId!,
                                                  category: selected!,
                                                  initialPlaylists: playlists,
                                                  initialCursor: cursor,
                                                  wideLayout: widget.wideLayout,
                                                ),
                                          ),
                                        ),
                                  child: const Text('查看全部 ›'),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 14),
                        if (loading && playlists.isEmpty)
                          const _PlaylistSkeleton()
                        else if (error != null && playlists.isEmpty)
                          const SizedBox.shrink()
                        else if (playlists.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: _status(
                              context,
                              Icons.album_outlined,
                              '这里暂时没有歌单',
                              '换一个分类或平台试试看。',
                            ),
                          )
                        else ...[
                          SizedBox(
                            height:
                                190 +
                                MediaQuery.textScalerOf(context).scale(42),
                            child: MouseDraggableScroll(
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.only(right: 22),
                                itemCount: playlists.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 14),
                                itemBuilder: (context, index) {
                                  final item = playlists[index];
                                  final heroTag = (playlistHeroScope, index);
                                  final platformId = providerId == 'mix'
                                      ? _platformId(item.ref)
                                      : null;
                                  return PlaylistCard(
                                    width: 152,
                                    playlist: item,
                                    heroTag: heroTag,
                                    cover: Artwork(
                                      url: item.artwork,
                                      radius: 14,
                                    ),
                                    subtitle: _playlistSubtitle(
                                      item,
                                      platformId,
                                    ),
                                    coverBadge: platformId == null
                                        ? null
                                        : _playlistPlatformBadge(platformId),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => PlaylistDetail(
                                          music: music,
                                          playlist: item,
                                          heroTag: heroTag,
                                          wideLayout: widget.wideLayout,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        if (chartLoading || charts.isNotEmpty) ...[
                          if (chartLoading)
                            const _SectionHeaderSkeleton()
                          else
                            const Text(
                              '热门榜单',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          const SizedBox(height: 12),
                          if (chartLoading)
                            const _ChartChipsSkeleton()
                          else
                            Padding(
                              padding: const EdgeInsets.only(right: 22),
                              child: LayoutBuilder(
                                builder: (context, constraints) => MenuAnchor(
                                  controller: chartMenu,
                                  animated: true,
                                  onAnimationStatusChanged: (status) =>
                                      setState(
                                        () => chartsExpanded =
                                            status.isForwardOrCompleted,
                                      ),
                                  style: MenuStyle(
                                    alignment: Alignment.bottomLeft,
                                    padding: const WidgetStatePropertyAll(
                                      EdgeInsets.zero,
                                    ),
                                    backgroundColor:
                                        const WidgetStatePropertyAll(
                                          Colors.transparent,
                                        ),
                                    surfaceTintColor:
                                        const WidgetStatePropertyAll(
                                          Colors.transparent,
                                        ),
                                  ),
                                  menuChildren: [
                                    _FrostedDiscoveryMenu(
                                      width: constraints.maxWidth,
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxHeight: 240,
                                        ),
                                        child: SingleChildScrollView(
                                          primary: false,
                                          child: Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: charts
                                                .map(chartChip)
                                                .toList(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  builder: (context, controller, child) => Row(
                                    children: [
                                      Expanded(
                                        child: Stack(
                                          children: [
                                            MouseDraggableScroll(
                                              child: SingleChildScrollView(
                                                controller:
                                                    chartScrollController,
                                                scrollDirection:
                                                    Axis.horizontal,
                                                child: Row(
                                                  children: charts
                                                      .map(
                                                        (chart) => Padding(
                                                          key: GlobalObjectKey(
                                                            chart,
                                                          ),
                                                          padding:
                                                              const EdgeInsets.only(
                                                                right: 8,
                                                              ),
                                                          child: chartChip(
                                                            chart,
                                                          ),
                                                        ),
                                                      )
                                                      .toList(),
                                                ),
                                              ),
                                            ),
                                            Positioned.fill(
                                              left: null,
                                              child: IgnorePointer(
                                                child: Container(
                                                  width: 14,
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      colors: [
                                                        scheme.shadow
                                                            .withValues(
                                                              alpha: 0,
                                                            ),
                                                        scheme.shadow
                                                            .withValues(
                                                              alpha: .12,
                                                            ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: chartsExpanded
                                            ? '收起榜单'
                                            : '更多榜单',
                                        onPressed: () => chartsExpanded
                                            ? controller.close()
                                            : controller.open(),
                                        icon: Icon(
                                          chartsExpanded
                                              ? Icons.keyboard_arrow_up
                                              : Icons.keyboard_arrow_down,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                        ],
                        if (chartLoading ||
                            (chartSongsLoading && chartSongs.isEmpty))
                          const _SectionHeaderSkeleton(showSongCount: true)
                        else
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: Row(
                              children: [
                                Expanded(
                                  child: chartHeading(
                                    chartTitle == null
                                        ? '${currentProvider?.name ?? '平台'}榜单'
                                        : chartTitle!,
                                  ),
                                ),
                                if (chartSongs.isNotEmpty)
                                  IconButton.filledTonal(
                                    tooltip: '播放榜单',
                                    onPressed: () => music.play(
                                      chartSongs.first,
                                      songs: chartSongs,
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded),
                                  ),
                              ],
                            ),
                          ),
                        if (chartSongs.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${chartSongs.length} 首歌曲',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        if (chartLoading ||
                            (chartSongsLoading && chartSongs.isEmpty))
                          _ChartSongsSkeleton(twoColumns: twoColumns)
                        else if (chartError != null && chartSongs.isEmpty)
                          const SizedBox.shrink()
                        else if (chartSongs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: _status(
                              context,
                              Icons.leaderboard_outlined,
                              charts.isEmpty ? '暂无榜单' : '选择榜单查看歌曲',
                              charts.isEmpty ? '可以切换其他平台试试。' : '点击上方榜单加载歌曲。',
                            ),
                          )
                        else if (!twoColumns)
                          ...chartSongs.map(
                            (song) => Padding(
                              padding: const EdgeInsets.only(right: 22),
                              child: QueueSongTile(
                                music: music,
                                song: song,
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: SizedBox(
                                    width: 54,
                                    height: 54,
                                    child: Artwork(url: song.cover, radius: 9),
                                  ),
                                  minTileHeight: 72,
                                  title: SongDetails(song: song),
                                ),
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: SongListLayout(
                              children: chartSongs
                                  .map(
                                    (song) => QueueSongTile(
                                      music: music,
                                      song: song,
                                      child: ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: SizedBox(
                                          width: 54,
                                          height: 54,
                                          child: Artwork(
                                            url: song.cover,
                                            radius: 9,
                                          ),
                                        ),
                                        minTileHeight: 72,
                                        title: SongDetails(song: song),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        if (chartCursor != null && selectedChart != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: Center(
                              child: chartError != null
                                  ? const SizedBox.shrink()
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      child: chartSongsLoading
                                          ? _ChartSongsSkeleton(
                                              twoColumns: twoColumns,
                                            )
                                          : const Text('上拉加载更多'),
                                    ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

bool _scrollingTowardEnd(ScrollNotification notification) =>
    (notification is ScrollUpdateNotification &&
        (notification.scrollDelta ?? 0) > 0) ||
    (notification is OverscrollNotification && notification.overscroll > 0);

class _DiscoveryEmptyState extends StatelessWidget {
  const _DiscoveryEmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('discovery_empty_state'),
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer.withValues(alpha: .55),
            scheme.surfaceContainerLow,
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.primary.withValues(alpha: .08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: .65),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    '发现音乐',
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              ExcludeSemantics(
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.primary.withValues(alpha: .1),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: .12),
                      width: 8,
                    ),
                  ),
                  child: Icon(
                    Icons.music_note_rounded,
                    size: 30,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            '让音乐，陪伴此刻',
            style: textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '留一点时间，给喜欢的旋律。',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscoveryMoodSection extends StatelessWidget {
  const _DiscoveryMoodSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '给日常一点旋律',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        const IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DiscoveryMoodCard(
                  icon: Icons.nights_stay_outlined,
                  title: '慢一点',
                  detail: '在旋律里放松',
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: _DiscoveryMoodCard(
                  icon: Icons.wb_sunny_outlined,
                  title: '专注此刻',
                  detail: '让思绪找到节奏',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DiscoveryMoodCard(
                  icon: Icons.directions_walk_rounded,
                  title: '自在漫步',
                  detail: '让音乐陪你走走',
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: _DiscoveryMoodCard(
                  icon: Icons.headphones_rounded,
                  title: '享受独处',
                  detail: '留一刻给自己',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Center(
          child: Text(
            '音乐，开心时入耳，难过时入心',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _DiscoveryMoodCard extends StatelessWidget {
  const _DiscoveryMoodCard({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: .6),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 20, color: scheme.primary),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            detail,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

Widget _status(
  BuildContext context,
  IconData icon,
  String title,
  String detail, {
  VoidCallback? action,
  String? label,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      children: [
        Icon(icon, color: scheme.primary, size: 34),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
        ),
        if (action != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextButton(onPressed: action, child: Text(label!)),
          ),
      ],
    ),
  );
}

class Artwork extends StatelessWidget {
  const Artwork({super.key, this.url, this.radius = 14});
  final String? url;
  final double radius;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Container(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: url == null || url!.isEmpty
          ? const Icon(Icons.music_note_rounded, size: 32)
          : Image(
              image: artworkImageProvider(url!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.music_note_rounded, size: 32),
            ),
    ),
  );
}

class _CategoryPlaylistsPage extends StatefulWidget {
  const _CategoryPlaylistsPage({
    required this.music,
    required this.providerId,
    required this.category,
    required this.initialPlaylists,
    required this.initialCursor,
    required this.wideLayout,
  });

  final MusicController music;
  final String providerId;
  final Map<String, dynamic> category;
  final List<PlaylistEntry> initialPlaylists;
  final String? initialCursor;
  final bool wideLayout;

  @override
  State<_CategoryPlaylistsPage> createState() => _CategoryPlaylistsPageState();
}

class _CategoryPlaylistsPageState extends State<_CategoryPlaylistsPage> {
  final Object playlistHeroScope = Object();
  late List<PlaylistEntry> playlists;
  String? cursor;
  bool loading = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    playlists = List.of(widget.initialPlaylists);
    cursor = widget.initialCursor;
  }

  Future<void> loadMore() async {
    if (loading || cursor == null) return;
    final requestedCursor = cursor!;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final (items, nextCursor) = await widget.music.recommendationPlaylists(
        widget.providerId,
        Map<String, dynamic>.from(widget.category['ref'] as Map),
        cursor: requestedCursor,
      );
      if (!mounted) return;
      if (nextCursor == requestedCursor) {
        throw const FormatException('歌单分页游标未变化');
      }
      setState(() {
        playlists = [...playlists, ...items];
        cursor = nextCursor;
        loading = false;
      });
    } catch (failure) {
      if (!mounted) return;
      AppErrors.report(failure, fallback: '加载歌单失败');
      setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MusicPageScaffold(
      music: widget.music,
      wideLayout: widget.wideLayout,
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const horizontalPadding = 24.0;
            const spacing = 14.0;
            final contentWidth = constraints.maxWidth;
            final gridWidth = (contentWidth - horizontalPadding * 2).clamp(
              0.0,
              double.infinity,
            );
            final columns = widget.wideLayout
                ? math.max(2, ((gridWidth + spacing) / 190).floor())
                : 2;
            final cardWidth =
                (gridWidth - spacing * (columns - 1)).clamp(
                  0.0,
                  double.infinity,
                ) /
                columns;
            final cardHeight =
                cardWidth + MediaQuery.textScalerOf(context).scale(72);
            return NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth == 0 &&
                    _scrollingTowardEnd(notification) &&
                    notification.metrics.extentAfter < 400 &&
                    !loading &&
                    !failed &&
                    cursor != null) {
                  unawaited(loadMore());
                }
                return false;
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  CollapsingTitleAppBar(title: '${widget.category['title']}歌单'),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      12,
                      horizontalPadding,
                      0,
                    ),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: spacing,
                        mainAxisSpacing: 16,
                        mainAxisExtent: cardHeight,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          if (index >= playlists.length) {
                            return const _PlaylistGridSkeletonCard();
                          }
                          final item = playlists[index];
                          final heroTag = (playlistHeroScope, index);
                          final platformId = widget.providerId == 'mix'
                              ? _platformId(item.ref)
                              : null;
                          return PlaylistCard(
                            playlist: item,
                            heroTag: heroTag,
                            cover: Artwork(url: item.artwork),
                            subtitle: _playlistSubtitle(item, platformId),
                            coverBadge: platformId == null
                                ? null
                                : _playlistPlatformBadge(platformId),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PlaylistDetail(
                                  music: widget.music,
                                  playlist: item,
                                  heroTag: heroTag,
                                  wideLayout: widget.wideLayout,
                                ),
                              ),
                            ),
                          );
                        },
                        childCount: playlists.length + (loading ? columns : 0),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 24, bottom: 24),
                      child: Center(
                        child: loading
                            ? const SizedBox.shrink()
                            : cursor == null
                            ? const Text('没有更多了')
                            : TextButton(
                                onPressed: loadMore,
                                child: const Text('加载更多'),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class PlaylistDetail extends StatefulWidget {
  const PlaylistDetail({
    super.key,
    required this.music,
    required this.playlist,
    this.heroTag,
    this.wideLayout = false,
    this.displayTitle,
  });
  final MusicController music;
  final PlaylistEntry playlist;
  final Object? heroTag;
  final String? displayTitle;
  final bool wideLayout;
  @override
  State<PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<PlaylistDetail> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  List<Song> songs = [];
  String? cursor, error;
  bool loading = false, loadingMore = false;
  bool collecting = false;
  int loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    loadGeneration++;
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (more && (loading || cursor == null)) return;
    final ticket = ++loadGeneration;
    final requestedCursor = more ? cursor : null;
    setState(() {
      loading = true;
      loadingMore = more;
      error = null;
    });
    try {
      final (items, next) = await widget.music.playlistSongs(
        widget.playlist,
        cursor: requestedCursor,
      );
      if (!mounted || ticket != loadGeneration) return;
      widget.music.notePlaylistSongs(widget.playlist, items);
      if (more && next == requestedCursor) {
        throw const FormatException('歌单分页游标未变化');
      }
      setState(() {
        songs = more ? [...songs, ...items] : items;
        cursor = next;
        loading = false;
      });
      if (next == null) {
        unawaited(
          widget.music
              .updateCollectedPlaylistTrackCount(widget.playlist, songs.length)
              .catchError((Object _) {}),
        );
      }
    } catch (failure) {
      if (mounted && ticket == loadGeneration) {
        setState(() {
          error = failure is CeruPluginException ? '' : '歌单加载失败，请检查音源或网络';
          AppErrors.report(failure, fallback: '歌单加载失败，请检查音源或网络');
          loading = false;
        });
      }
    }
  }

  Future<void> collect() async {
    if (collecting) return;
    setState(() => collecting = true);
    String? id;
    try {
      id = await widget.music.collectPlaylist(
        widget.playlist,
        trackCount: !loading && error == null && cursor == null
            ? songs.length
            : null,
      );
    } catch (failure) {
      if (mounted) AppErrors.report(failure, fallback: '收藏歌单失败，请重试');
    } finally {
      if (mounted) setState(() => collecting = false);
    }
    if (!mounted || id == null) return;
    _messengerKey.currentState?.showSnackBar(
      const SnackBar(content: Text('已收藏到我的歌单')),
    );
  }

  Widget _playlistActions() {
    final copy = widget.music.collectedPlaylist(widget.playlist);
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        FilledButton.icon(
          onPressed: songs.isEmpty
              ? null
              : () => widget.music.play(
                  songs.first,
                  songs: songs,
                  playlist: widget.playlist,
                  cursor: cursor,
                ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('播放全部'),
        ),
        OutlinedButton.icon(
          onPressed: collecting || copy != null ? null : collect,
          icon: Icon(
            copy == null
                ? Icons.favorite_border_rounded
                : Icons.favorite_rounded,
            color: copy == null
                ? null
                : Theme.of(context).brightness == Brightness.dark
                ? Colors.red.shade400
                : Colors.red.shade600,
          ),
          label: Text(
            collecting
                ? '正在收藏…'
                : copy == null
                ? '收藏歌单'
                : '已收藏',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.music,
      builder: (context, _) => MusicPageScaffold(
        music: widget.music,
        wideLayout: widget.wideLayout,
        messengerKey: _messengerKey,
        appBar: AppBar(
          title: const Text('歌单详情'),
          leading: appBarBackButton(context),
        ),
        body: SafeArea(
          child: WidePageContent(
            wideLayout: widget.wideLayout,
            child: RefreshIndicator(
              onRefresh: load,
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0 &&
                      _scrollingTowardEnd(notification) &&
                      notification.metrics.extentAfter < 200 &&
                      cursor != null &&
                      !loading) {
                    unawaited(load(more: true));
                  }
                  return false;
                },
                child: CustomScrollView(
                  physics: const ClampingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 36),
                      sliver: SliverList.list(
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final actionsBesideCover =
                                  widget.wideLayout &&
                                  constraints.maxWidth >= 480;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 118,
                                        height: 118,
                                        child: widget.heroTag == null
                                            ? Artwork(
                                                url: widget.playlist.artwork,
                                              )
                                            : PlaylistCoverHero(
                                                tag: widget.heroTag!,
                                                child: Artwork(
                                                  url: widget.playlist.artwork,
                                                ),
                                              ),
                                      ),
                                      const SizedBox(width: 18),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              widget.displayTitle ??
                                                  widget.playlist.title,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Text(
                                              widget.playlist.subtitle,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                            if (actionsBesideCover) ...[
                                              const SizedBox(height: 18),
                                              _playlistActions(),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!actionsBesideCover) ...[
                                    const SizedBox(height: 18),
                                    _playlistActions(),
                                  ],
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 28),
                          if (loading && songs.isEmpty)
                            _PlaylistSongsSkeleton(
                              showHeader: true,
                              wideLayout: widget.wideLayout,
                            )
                          else ...[
                            Text(
                              '歌曲  ${songs.length}',
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (songs.isEmpty && error != null)
                              Center(
                                child: Column(
                                  children: [
                                    if (error!.isNotEmpty) Text(error!),
                                    TextButton(
                                      onPressed: load,
                                      child: const Text('重试'),
                                    ),
                                  ],
                                ),
                              )
                            else if (songs.isEmpty && error == null)
                              _status(
                                context,
                                Icons.music_off_outlined,
                                '歌单里暂时没有歌曲',
                                '试试其他歌单吧。',
                              )
                            else if (widget.wideLayout)
                              SongListLayout(
                                children: songs.map((song) {
                                  return QueueSongTile(
                                    music: widget.music,
                                    playlist: widget.playlist,
                                    song: song,
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: SizedBox(
                                        width: 52,
                                        height: 52,
                                        child: Artwork(
                                          url: song.cover,
                                          radius: 9,
                                        ),
                                      ),
                                      minTileHeight: 72,
                                      title: SongDetails(
                                        song: song,
                                        showAlbum: true,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              )
                            else
                              ...songs.map((song) {
                                return QueueSongTile(
                                  music: widget.music,
                                  playlist: widget.playlist,
                                  song: song,
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: SizedBox(
                                      width: 52,
                                      height: 52,
                                      child: Artwork(
                                        url: song.cover,
                                        radius: 9,
                                      ),
                                    ),
                                    minTileHeight: 72,
                                    title: SongDetails(
                                      song: song,
                                      showAlbum: true,
                                    ),
                                  ),
                                );
                              }),
                          ],
                          if (loading && loadingMore && songs.isNotEmpty)
                            _PlaylistSongsSkeleton(
                              wideLayout: widget.wideLayout,
                            )
                          else if (cursor != null && error == null && !loading)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                child: Text('上拉加载更多'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
