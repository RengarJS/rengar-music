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
  child: Container(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .9),
      shape: BoxShape.circle,
    ),
    child: PlatformIcon(id: id, size: 18),
  ),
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
    this.searchBar,
    this.leftPadding = 22,
    this.wideLayout = false,
  });
  final MusicController music;
  final Widget? searchBar;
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
  final MenuController categoryMenu = MenuController();
  final MenuController chartMenu = MenuController();
  final ScrollController categoryScrollController = ScrollController();
  final ScrollController chartScrollController = ScrollController();
  bool categoriesExpanded = false, chartsExpanded = false;
  String? error, chartError;
  int providerGeneration = 0, listGeneration = 0, chartGeneration = 0;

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

  Future<void> loadProvider(String id) async {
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
        if (available) await loadProvider(providerId!);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 &&
              _scrollingTowardEnd(notification) &&
              notification.metrics.extentAfter < 200 &&
              chartCursor != null &&
              selectedChart != null &&
              !chartSongsLoading &&
              chartError == null) {
            unawaited(selectChart(selectedChart!, more: true));
          }
          return false;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final rightInset = widget.wideLayout
                ? (constraints.maxWidth - widget.leftPadding - 1200).clamp(
                    0.0,
                    double.infinity,
                  )
                : 0.0;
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
                      if (widget.searchBar != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child: widget.searchBar!,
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
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: _status(
                              context,
                              Icons.cloud_off_outlined,
                              '暂时无法加载',
                              error!,
                              action: () => selected == null
                                  ? loadProvider(providerId!)
                                  : loadCategory(selected!),
                              label: '重试',
                            ),
                          )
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
                          const _ChartSongsSkeleton()
                        else if (chartError != null && chartSongs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: _status(
                              context,
                              Icons.leaderboard_outlined,
                              chartError!,
                              '平台可能暂未提供榜单，或网络暂不可用。',
                              action: () {
                                if (selectedChart != null) {
                                  selectChart(selectedChart!);
                                } else {
                                  setState(() {
                                    chartLoading = true;
                                    chartError = null;
                                  });
                                  loadCharts(providerId!, providerGeneration);
                                }
                              },
                              label: '重试',
                            ),
                          )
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
                            child: LayoutBuilder(
                              builder: (context, constraints) => Wrap(
                                spacing: 24,
                                children: chartSongs
                                    .map(
                                      (song) => SizedBox(
                                        width: (constraints.maxWidth - 24) / 2,
                                        child: QueueSongTile(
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
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          ),
                        if (chartError != null && chartSongs.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: Text(
                              chartError!,
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                        if (chartCursor != null && selectedChart != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: Center(
                              child: chartError != null
                                  ? TextButton(
                                      onPressed: () => selectChart(
                                        selectedChart!,
                                        more: true,
                                      ),
                                      child: const Text('重试'),
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      child: chartSongsLoading
                                          ? const _ChartSongsSkeleton()
                                          : const Text('上拉加载更多'),
                                    ),
                            ),
                          ),
                        if (music.playbackError != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: TextButton(
                              onPressed: music.retryPlayback,
                              child: Text(
                                music.pluginPlaybackError
                                    ? '重试'
                                    : '${music.playbackError} · 重试',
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
    } catch (_) {
      if (!mounted) return;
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
            final contentWidth = widget.wideLayout
                ? constraints.maxWidth.clamp(0.0, 1200.0)
                : constraints.maxWidth;
            final gridWidth = (contentWidth - horizontalPadding * 2).clamp(
              0.0,
              double.infinity,
            );
            final columns = widget.wideLayout
                ? ((gridWidth + spacing) / 190).floor().clamp(2, 6)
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
                      horizontalPadding + constraints.maxWidth - contentWidth,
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
                      padding: EdgeInsets.only(
                        top: 24,
                        right: constraints.maxWidth - contentWidth,
                        bottom: 24,
                      ),
                      child: Center(
                        child: loading
                            ? const SizedBox.shrink()
                            : cursor == null
                            ? const Text('没有更多了')
                            : TextButton(
                                onPressed: loadMore,
                                child: Text(failed ? '加载失败，点击重试' : '加载更多'),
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
  });
  final MusicController music;
  final PlaylistEntry playlist;
  final Object? heroTag;
  final bool wideLayout;
  @override
  State<PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<PlaylistDetail> {
  List<Song> songs = [];
  String? cursor, error;
  bool loading = false, loadingMore = false, failedMore = false;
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
    } catch (failure) {
      if (mounted && ticket == loadGeneration) {
        setState(() {
          error = failure is CeruPluginException ? '' : '歌单加载失败，请检查音源或网络';
          failedMore = more;
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.music,
      builder: (context, _) => MusicPageScaffold(
        music: widget.music,
        wideLayout: widget.wideLayout,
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
                      !loading &&
                      error == null) {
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
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 118,
                                height: 118,
                                child: widget.heroTag == null
                                    ? Artwork(url: widget.playlist.artwork)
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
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
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 28),
                          if (loading && songs.isEmpty)
                            const _PlaylistSongsSkeleton(showHeader: true)
                          else ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '歌曲  ${songs.length}',
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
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
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (songs.isEmpty && error == null)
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
                          if (widget.music.playbackError != null)
                            TextButton(
                              onPressed: widget.music.retryPlayback,
                              child: Text(
                                widget.music.pluginPlaybackError
                                    ? '重试'
                                    : '${widget.music.playbackError} · 重试',
                              ),
                            ),
                          if (error != null)
                            TextButton(
                              onPressed: () => load(more: failedMore),
                              child: Text(
                                error!.isEmpty ? '重试' : '$error · 重试',
                              ),
                            ),
                          if (loading && loadingMore && songs.isNotEmpty)
                            const _PlaylistSongsSkeleton()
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
