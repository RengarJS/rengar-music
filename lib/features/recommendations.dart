import 'package:rengar_music/core/app_errors.dart';

import 'dart:math' as math;
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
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

Future<(List<PlaylistEntry>, String?)> _loadDiscoveryPlaylists(
  MusicController music,
  String providerId,
  Map<String, dynamic> ref, {
  String? cursor,
  List? previews,
}) async {
  final sourceId = ref['sourceId'] as String;
  final source = music.sources.where((s) => s.id == sourceId).firstOrNull;
  if (source == null) throw const FormatException('音源已删除');
  final category = ref['id'] as String;
  final platform =
      providerId == source.aggregate?.id && category.startsWith('platform-')
      ? category.substring(9)
      : providerId;
  final provider = platform == source.aggregate?.id
      ? source.aggregate
      : source.platforms.where((p) => p.id == platform).firstOrNull;
  if (provider?.capabilities.contains('playlist.list') != true) {
    return (
      [
        for (final item in previews ?? [])
          PlaylistEntry.fromPlugin(
            Map<String, dynamic>.from(item as Map),
            sourceId,
          ),
      ],
      null,
    );
  }
  final (items, next) = await music.discoveryPlaylists(
    sourceId,
    platform,
    category.startsWith('platform-') ? 'hot' : category,
    cursor: cursor,
  );
  return (
    items.map((item) => PlaylistEntry.fromPlugin(item, sourceId)).toList(),
    next,
  );
}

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
    this.categoryMenu,
    this.chartMenu,
    this.searchActive = false,
    this.searchBar,
    this.searchBarBuilder,
    this.leftPadding = 22,
    this.wideLayout = false,
  });
  final MusicController music;
  final MenuController? categoryMenu;
  final MenuController? chartMenu;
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

  final _categoryMenu = MenuController();
  final _chartMenu = MenuController();
  MenuController get categoryMenu => widget.categoryMenu ?? _categoryMenu;
  MenuController get chartMenu => widget.chartMenu ?? _chartMenu;
  List<Map<String, dynamic>> discovery = [];
  MusicSource? sourceSnapshot;
  int sourceRevision = -1;
  bool wasAvailable = false;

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
  void reassemble() {
    super.reassemble();
    widget.music.removeListener(syncSelection);
    widget.music.addListener(syncSelection);
    syncSelection(force: true);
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

  void syncSelection({bool force = false}) {
    if (!mounted) return;
    final active = widget.music.selectedSource;
    final selectedId = widget.music.selectedProvider;
    final nextAvailable = widget.music.recommendationProviders.any(
      (p) => p.id == selectedId,
    );
    if (!force &&
        identical(sourceSnapshot, active) &&
        sourceId == active?.id &&
        providerId == selectedId &&
        sourceRevision == widget.music.sourceRevision &&
        wasAvailable == nextAvailable) {
      return;
    }
    sourceSnapshot = active;
    sourceRevision = widget.music.sourceRevision;
    wasAvailable = nextAvailable;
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
    try {
      final result = await widget.music.discover(id);
      if (!mounted || ticket != providerGeneration) return;
      discovery = result;
      final section =
          result.where((s) => s['id'] == 'recommend').firstOrNull ??
          result
              .where(
                (s) => flatten(s['children'] as List, 'playlist').isNotEmpty,
              )
              .firstOrNull;
      final nodes = section == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(section['children'] as List);
      final groups =
          nodes.isNotEmpty && nodes.every((n) => n['children'] is List)
          ? nodes
          : <Map<String, dynamic>>[
              {'id': 'hot', 'title': '热门', 'children': nodes},
            ];
      final nextCategories = [
        for (final group in groups)
          {
            'title': group['title'],
            'items': flatten(group['children'] as List, 'playlist'),
            'ref': {'id': group['id'], 'providerId': id, 'sourceId': sourceId},
          },
      ];
      setState(() {
        categories = nextCategories;
        categoriesLoading = false;
        if (categories.isEmpty) loading = false;
      });
      await Future.wait([
        if (categories.isNotEmpty)
          loadCategory(categories.first)
        else
          Future<void>.value(),
        loadCharts(id, ticket),
      ]);
    } catch (failure) {
      if (!mounted || ticket != providerGeneration) return;
      setState(() {
        loading = false;
        categoriesLoading = false;
        chartLoading = false;
        error = '加载发现页失败，请重试';
      });
      AppErrors.report(failure, fallback: '加载发现页失败');
    }
  }

  List<Map<String, dynamic>> flatten(List nodes, String kind) => [
    for (final node in nodes)
      if (node['kind'] == kind)
        Map<String, dynamic>.from(node as Map)
      else if (node['children'] is List)
        ...flatten(node['children'] as List, kind),
  ];

  void selectProvider(String id) {
    final music = widget.music;
    if (![
      ...music.searchProviders,
      ...music.recommendationProviders,
    ].any((provider) => provider.id == id)) {
      return;
    }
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

  Future<void> loadCharts(String id, int ticket) async {
    try {
      final result = [
        for (final section in discovery)
          ...flatten(section['children'] as List, 'rank'),
      ];
      final unique = <(String, String), Map<String, dynamic>>{};
      for (final item in result) {
        unique[(item['provider'] as String, item['id'] as String)] = {
          ...item,
          'ref': {'id': item['id'], 'providerId': item['provider']},
        };
      }
      final entries = unique.values.toList();
      if (!mounted || ticket != providerGeneration) return;
      setState(() {
        charts = entries;
        chartLoading = false;
      });
      if (entries.isNotEmpty && selectedChart == null) {
        await selectChart(entries.first);
      }
    } catch (failure) {
      if (mounted && ticket == providerGeneration) {
        setState(() {
          chartLoading = false;
          chartError = failure is PluginException ? '' : '暂时无法加载榜单';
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
      final requested = more ? chartCursor : null;
      final (songs, nextCursor) = await widget.music.rankSongs(
        PlaylistEntry.fromPlugin(chart, sourceId!),
        cursor: requested,
      );
      if (more && nextCursor != null && requested == nextCursor) {
        throw const FormatException('榜单分页游标未变化');
      }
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
        chartError = failure is PluginException ? '' : '暂时无法加载榜单歌曲';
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
      final (items, nextCursor) = await _loadDiscoveryPlaylists(
        widget.music,
        providerId!,
        Map<String, dynamic>.from(category['ref'] as Map),
        previews: category['items'] as List?,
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
          error = failure is PluginException ? '' : '加载歌单失败，请检查网络后重试';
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
    final id =
        chart['provider'] as String? ??
        (ref is Map ? ref['providerId'] as String? : null);
    final prefix = id == null ? null : '${PlatformIcon.names[id] ?? id} · ';
    final hasPrefix = prefix != null && title.startsWith(prefix);
    return ChoiceChip(
      label: id != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: PlatformIcon.names[id] ?? id,
                  child: PlatformIcon(id: id, size: 18),
                ),
                const SizedBox(width: 2),
                Text(hasPrefix ? title.substring(prefix.length) : title),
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
    final id = providerId == 'aggregate' && ref is Map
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
              !chartSongsLoading &&
              chartError == null) {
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
                          TextButton(
                            onPressed: selected == null
                                ? () => loadProvider(
                                    providerId!,
                                    forceRefresh: true,
                                  )
                                : () => loadCategory(selected!),
                            child: const Text('加载歌单失败，点击重试'),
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
                                  final platformId = providerId == 'aggregate'
                                      ? item.provider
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
                          TextButton(
                            onPressed: selectedChart == null
                                ? () => loadCharts(
                                    providerId!,
                                    providerGeneration,
                                  )
                                : () => selectChart(selectedChart!),
                            child: const Text('榜单加载失败，点击重试'),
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
                                  ? TextButton(
                                      onPressed: () => selectChart(
                                        selectedChart!,
                                        more: true,
                                      ),
                                      child: const Text('榜单加载失败，点击重试'),
                                    )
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
      final (items, nextCursor) = await _loadDiscoveryPlaylists(
        widget.music,
        widget.providerId,
        Map<String, dynamic>.from(widget.category['ref'] as Map),
        cursor: requestedCursor,
      );
      if (!mounted) return;
      if (nextCursor == requestedCursor) {
        throw const FormatException('歌单分页游标未变化');
      }
      setState(() {
        playlists = <(String, String), PlaylistEntry>{
          for (final item in [...playlists, ...items])
            (item.provider, item.id): item,
        }.values.toList();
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
                          final platformId = widget.providerId == 'aggregate'
                              ? item.provider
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
                                child: Text(failed ? '歌单加载失败，点击重试' : '加载更多'),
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
    this.isRank = false,
  });
  final MusicController music;
  final PlaylistEntry playlist;
  final Object? heroTag;
  final String? displayTitle;
  final bool wideLayout;
  final bool isRank;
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
      final loadSongs = widget.isRank
          ? widget.music.rankSongs
          : widget.music.playlistSongs;
      final (items, next) = await loadSongs(
        widget.playlist,
        cursor: requestedCursor,
      );
      if (!mounted || ticket != loadGeneration) return;
      if (!widget.isRank) {
        widget.music.notePlaylistSongs(widget.playlist, items);
      }
      if (more && next == requestedCursor) {
        throw const FormatException('歌单分页游标未变化');
      }
      setState(() {
        songs = more ? [...songs, ...items] : items;
        cursor = next;
        loading = false;
      });
      if (next == null && !widget.isRank) {
        unawaited(
          widget.music
              .updateCollectedPlaylistTrackCount(widget.playlist, songs.length)
              .catchError((Object _) {}),
        );
      }
    } catch (failure) {
      if (mounted && ticket == loadGeneration) {
        setState(() {
          error = failure is PluginException
              ? ''
              : widget.isRank
              ? '榜单加载失败，请检查音源或网络'
              : '歌单加载失败，请检查音源或网络';
          AppErrors.report(
            failure,
            fallback: widget.isRank ? '榜单加载失败，请检查音源或网络' : '歌单加载失败，请检查音源或网络',
          );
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
    final copy = widget.isRank
        ? null
        : widget.music.collectedPlaylist(widget.playlist);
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
                  playlist: widget.isRank ? null : widget.playlist,
                  cursor: widget.isRank ? null : cursor,
                ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('播放全部'),
        ),
        if (!widget.isRank)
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
          title: Text(widget.isRank ? '榜单详情' : '歌单详情'),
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
                                widget.isRank ? '榜单里暂时没有歌曲' : '歌单里暂时没有歌曲',
                                '试试其他内容吧。',
                              )
                            else if (widget.wideLayout)
                              SongListLayout(
                                children: songs.map((song) {
                                  return QueueSongTile(
                                    music: widget.music,
                                    playlist: widget.isRank
                                        ? null
                                        : widget.playlist,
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
                                  playlist: widget.isRank
                                      ? null
                                      : widget.playlist,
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
                          else if (cursor != null &&
                              !loading &&
                              songs.isNotEmpty)
                            Center(
                              child: TextButton(
                                onPressed: () => load(more: true),
                                child: Text(error == null ? '加载更多' : '重新加载'),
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
