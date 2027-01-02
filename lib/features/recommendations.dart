import 'package:rengar_music/features/widgets/skeleton_pulse.dart';
import 'package:rengar_music/core/inset_glass_row.dart';
import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/mobile_pickers.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:rengar_music/features/sheet_header.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/app_errors.dart';

import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/mouse_draggable_scroll.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';
import 'package:rengar_music/features/widgets/paged_scroll_view.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

part 'recommendations_skeleton.dart';

const _platformNames = {
  'tx': 'QQ音乐',
  'wy': '网易云音乐',
  'kg': '酷狗音乐',
  'kw': '酷我音乐',
  'mg': '咪咕音乐',
  'qs': '汽水音乐',
  'am': 'Apple Music',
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
  required PluginCancellationToken cancellationToken,
  List? previews,
}) async {
  final sourceId = ref['sourceId'] as String;
  final source = music.dataSource(sourceId);
  if (source == null) throw const FormatException('音源已删除');
  final category = ref['id'] as String?;
  final platform =
      category != null &&
          providerId == source.aggregate?.id &&
          category.startsWith('platform-')
      ? category.substring(9)
      : providerId;
  final provider = platform == source.aggregate?.id
      ? source.aggregate
      : source.platforms.where((p) => p.id == platform).firstOrNull;
  if (category == null ||
      provider?.capabilities.contains('playlist.list') != true) {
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
    cancellationToken: cancellationToken,
    cursor: cursor,
  );
  return (
    items.map((item) => PlaylistEntry.fromPlugin(item, sourceId)).toList(),
    next,
  );
}

class _FrostedDiscoveryMenu extends StatelessWidget {
  const _FrostedDiscoveryMenu({
    required this.button,
    required this.width,
    required this.child,
  });

  final GlobalKey button;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return DecoratedBox(
      decoration: BoxDecoration(boxShadow: silk.popoverShadows),
      child: ClipPath(
        clipper: BubbleClipper((size) {
          final target =
              button.currentContext?.findRenderObject() as RenderBox?;
          final menu = context.findRenderObject() as RenderBox;
          if (target == null) return Offset(size.width - 24, 0);
          return menu.globalToLocal(
            target.localToGlobal(target.size.center(Offset.zero)),
          );
        }),
        child: AppGlass(
          radius: 0,
          panel: true,
          child: SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class Recommendations extends StatefulWidget {
  const Recommendations({
    super.key,
    required this.music,
    this.onManagePlugins,
    this.categoryMenu,
    this.chartMenu,
    this.searchActive = false,
    this.searchBar,
    this.searchBarBuilder,

    this.topInset = 0,
    this.leftPadding = 22,
    this.wideLayout = false,
  });
  final MusicController music;
  final VoidCallback? onManagePlugins;
  final MenuController? categoryMenu;
  final MenuController? chartMenu;
  final bool searchActive;
  final Widget? searchBar;
  final double topInset;
  final Widget Function(ValueChanged<String> onPlatformSelected)?
  searchBarBuilder;
  final double leftPadding;
  final bool wideLayout;

  @override
  State<Recommendations> createState() => RecommendationsState();
}

class RecommendationsState extends State<Recommendations> {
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
  PluginCancellationToken? providerRequest, listRequest, chartRequest;

  void cancelRequests() {
    providerRequest?.cancel();
    listRequest?.cancel();
    chartRequest?.cancel();
  }

  final _categoryButton = GlobalKey();
  final _categoryMenu = MenuController();
  final _chartButton = GlobalKey();
  final _chartMenu = MenuController();
  MenuController get categoryMenu => widget.categoryMenu ?? _categoryMenu;
  MenuController get chartMenu => widget.chartMenu ?? _chartMenu;
  String? playlistSectionTitle, rankSectionTitle;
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
    cancelRequests();
    super.dispose();
  }

  void syncSelection({bool force = false}) {
    if (!mounted) return;
    final active = widget.music.discoverySource(widget.music.selectedProvider);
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
    cancelRequests();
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
      playlistSectionTitle = rankSectionTitle = null;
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
    cancelRequests();
    final ticket = providerRequest = PluginCancellationToken();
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
      playlistSectionTitle = rankSectionTitle = null;
      chartCursor = null;
      cursor = null;
    });
    try {
      final result = await widget.music.discover(id, cancellationToken: ticket);
      if (!mounted || ticket.isCancelled) return;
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
      final grouped = nodes.every((node) => node['children'] is List);
      playlistSectionTitle = section?['title'] as String?;
      rankSectionTitle =
          result
                  .where(
                    (s) => flatten(s['children'] as List, 'rank').isNotEmpty,
                  )
                  .firstOrNull?['title']
              as String?;
      final nextCategories = [
        if (grouped)
          for (final group in nodes)
            {
              'title': group['title'],
              'items': flatten(group['children'] as List, 'playlist'),
              'ref': {
                'id': group['id'],
                'providerId': id,
                'sourceId': sourceId,
              },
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
        else if (!grouped)
          loadCategory({
            'title': playlistSectionTitle,
            'items': flatten(nodes, 'playlist'),
            'ref': {'sourceId': sourceId},
          }),
        loadCharts(ticket),
      ]);
    } catch (failure) {
      if (!mounted || ticket.isCancelled) return;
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
      if (music.browsingSource != null &&
          music.recommendationProviders.any((provider) => provider.id == id)) {
        unawaited(loadProvider(id, forceRefresh: true));
      }
      return;
    }
    music.clearRecommendationCache();
    unawaited(music.selectProvider(id));
  }

  Future<void> loadCharts(PluginCancellationToken ticket) async {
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
      if (!mounted || ticket.isCancelled) return;
      setState(() {
        charts = entries;
        chartLoading = false;
      });
      if (entries.isNotEmpty && selectedChart == null) {
        await selectChart(entries.first);
      }
    } catch (failure) {
      if (mounted && !ticket.isCancelled) {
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
    chartRequest?.cancel();
    final ticket = chartRequest = PluginCancellationToken();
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
        cancellationToken: ticket,
        cursor: requested,
      );
      if (more && nextCursor != null && requested == nextCursor) {
        throw const FormatException('榜单分页游标未变化');
      }
      if (!mounted || ticket.isCancelled) return;
      setState(() {
        chartSongs = more ? [...chartSongs, ...songs] : songs;
        chartCursor = nextCursor;
        chartSongsLoading = false;
      });
    } catch (failure) {
      if (!mounted || ticket.isCancelled) return;
      setState(() {
        chartSongsLoading = false;
        chartError = failure is PluginException ? '' : '暂时无法加载榜单歌曲';
        AppErrors.report(failure, fallback: '暂时无法加载榜单歌曲');
      });
    }
  }

  Future<void> loadCategory(Map<String, dynamic> category) async {
    listRequest?.cancel();
    final ticket = listRequest = PluginCancellationToken();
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
        cancellationToken: ticket,
        previews: category['items'] as List?,
      );
      if (!mounted || ticket.isCancelled) return;
      setState(() {
        playlists = items;
        cursor = nextCursor;
        loading = false;
      });
    } catch (failure) {
      if (mounted && !ticket.isCancelled) {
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

  Widget chartChip(Map<String, dynamic> chart, {bool expanded = false}) {
    final title = chart['title'] as String;
    final ref = chart['ref'];
    final id =
        chart['provider'] as String? ??
        (ref is Map ? ref['providerId'] as String? : null);
    final prefix = id == null ? null : '${PlatformIcon.names[id] ?? id} · ';
    final hasPrefix = prefix != null && title.startsWith(prefix);
    final label = providerId == 'aggregate' && id != null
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
        : Text(title);
    return discoveryChip(
      selected: identical(selectedChart, chart),
      expanded: expanded,
      label: label,
      onTap: () {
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

  Widget discoveryChip({
    required bool selected,
    required Widget label,
    required VoidCallback onTap,
    bool expanded = false,
  }) {
    final silk = context.silk;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          color: selected ? silk.accentText : silk.label2,
        ),
        child: label,
      ),
    );
    final chip = Semantics(
      selected: selected,
      child: expanded
          ? DecoratedBox(
              decoration: BoxDecoration(
                gradient: selected ? silk.chipActiveGradient : null,
                color: selected ? null : silk.fill2,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected ? silk.chipActiveBorder : silk.separator,
                  width: 0.9,
                ),
                boxShadow: selected ? silk.chipActiveShadows : null,
              ),
              child: InsetGlassButton(
                selected: selected,
                onTap: onTap,
                child: content,
              ),
            )
          : InsetGlassButton(
              selected: selected,
              onTap: onTap,
              child: content,
            ),
    );
    return Material(type: MaterialType.transparency, child: chip);
  }

  Future<void> _showMobilePickerSheet({
    required String title,
    required List<Widget> chips,
  }) => showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(
      alpha: context.silk.isDark ? 0.54 : 0.32,
    ),
    isScrollControlled: true,
    useSafeArea: false,
    builder: (sheetContext) => SheetBody(
      heightFactor: null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetHeader(
            title: title,
            trailing: GlassButton.ghost(
              compact: true,
              foregroundColor: sheetContext.silk.accentText,
              onPressed: () => Navigator.of(sheetContext).pop(),
              label: const Text('完成'),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.5,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 10, runSpacing: 10, children: chips),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget categoryChip(Map<String, dynamic> category, {bool expanded = false}) =>
      discoveryChip(
        selected: identical(selected, category),
        expanded: expanded,
        label: Text('${category['title']}'),
        onTap: () {
          if (categoryMenu.isOpen) categoryMenu.close();
          loadCategory(category);
          revealCategory(category);
        },
      );

  @override
  Widget build(BuildContext context) {
    if (widget.searchActive) return const SizedBox.shrink();

    final music = widget.music;
    final active = music.browsingSource;
    final scheme = Theme.of(context).colorScheme;
    final available =
        active != null &&
        providerId != null &&
        music.recommendationProviders.any(
          (provider) => provider.id == providerId,
        );
    return LayoutBuilder(
      builder: (context, constraints) {
        const rightInset = 0.0;
        final twoColumns =
            widget.wideLayout &&
            constraints.maxWidth - widget.leftPadding - rightInset >= 760;
        final searchBar =
            widget.searchBarBuilder?.call(selectProvider) ?? widget.searchBar;
        final hasTitleBarSearch = widget.topInset > 0 && searchBar == null;
        if (active == null && widget.wideLayout) {
          return Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    hasTitleBarSearch
                        ? widget.topInset + 16
                        : widget.topInset + (searchBar == null ? 24 : 105),
                    24,
                    24 + PlayerInset.of(context),
                  ),
                  child: SizedBox(
                    width: 880,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DiscoveryEmptyState(widget.onManagePlugins),
                        const SizedBox(height: 28),
                        _DiscoveryMoodSection(
                          singleRow: constraints.maxWidth - 48 >= 760,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (searchBar != null)
                Positioned(
                  top: widget.topInset + 24,
                  left: 24,
                  right: 24,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 880),
                      child: searchBar,
                    ),
                  ),
                ),
            ],
          );
        }
        final content = PagedScrollView(
          onRefresh: () async {
            if (!available) return music.ensureCatalog();
            await loadProvider(providerId!, forceRefresh: true);
          },
          loading: chartSongsLoading,
          failed: chartError != null,
          onLoadMore: chartCursor == null || selectedChart == null
              ? null
              : () => selectChart(selectedChart!, more: true),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                widget.leftPadding,
                hasTitleBarSearch
                    ? widget.topInset + 16
                    : widget.topInset + (searchBar == null ? 16 : 86),
                rightInset,
                36,
              ),
              sliver: SliverList.list(
                children: [
                  if (!hasTitleBarSearch) const SizedBox(height: 27),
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
                            elevation: const WidgetStatePropertyAll(0),
                            shape: const WidgetStatePropertyAll(
                              RoundedRectangleBorder(),
                            ),
                            shadowColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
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
                              button: _categoryButton,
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
                                            expanded: true,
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
                                        controller: categoryScrollController,
                                        scrollDirection: Axis.horizontal,
                                        child: InsetGlassRow(
                                          selectedIndex: categories.indexWhere(
                                            (item) => identical(item, selected),
                                          ),
                                          children: [
                                            for (final category in categories)
                                              KeyedSubtree(
                                                key: GlobalObjectKey(category),
                                                child: categoryChip(category),
                                              ),
                                          ],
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
                              InsetGlassIconButton(
                                target: const Size.square(40),
                                key: _categoryButton,
                                tooltip: categoriesExpanded ? '收起分类' : '更多分类',
                                onPressed: () {
                                  if (isMobileDevice(context)) {
                                    _showMobilePickerSheet(
                                      title: '全部分类',
                                      chips: [
                                        for (final category in categories)
                                          discoveryChip(
                                            selected: identical(
                                              selected,
                                              category,
                                            ),
                                            expanded: true,
                                            label: Text('${category['title']}'),
                                            onTap: () {
                                              Navigator.of(context).pop();
                                              loadCategory(category);
                                              revealCategory(category);
                                            },
                                          ),
                                      ],
                                    );
                                    return;
                                  }
                                  categoriesExpanded
                                      ? controller.close()
                                      : controller.open();
                                },
                                icon: Icon(
                                  categoriesExpanded
                                      ? SolarIconsOutline.altArrowUp
                                      : SolarIconsOutline.altArrowDown,
                                  size: 20,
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
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _DiscoveryEmptyState(widget.onManagePlugins),
                                const SizedBox(height: 28),
                                const _DiscoveryMoodSection(),
                              ],
                            )
                          : music.needsCatalog
                          ? EmptyStateView(
                              icon: SolarIconsOutline.musicNotes,
                              title: music.loadingCatalog
                                  ? '正在加载平台数据'
                                  : '平台数据暂不可用',
                              action: music.loadingCatalog
                                  ? null
                                  : TextButton(
                                      onPressed: music.ensureCatalog,
                                      child: const Text('重新加载'),
                                    ),
                              framed: true,
                            )
                          : const EmptyStateView(
                              icon: SolarIconsOutline.widgetAdd,
                              title: '当前没有可用的发现平台',
                              subtitle: '请切换平台或音源',
                              framed: true,
                            ),
                    )
                  else ...[
                    if (loading && playlists.isEmpty)
                      const _SectionHeaderSkeleton(showAction: true)
                    else if (playlistSectionTitle != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 22),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                playlistSectionTitle!,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            InsetGlassRow(
                              selectedIndex: 0,
                              children: [
                                TextButton(
                                  onPressed:
                                      selected == null ||
                                          playlists.isEmpty ||
                                          loading
                                      ? null
                                      : () {
                                          final id = providerId!;
                                          final category = selected!;
                                          final initial = playlists;
                                          final nextCursor = cursor;
                                          final wideLayout = widget.wideLayout;
                                          Navigator.of(context).push(
                                            desktopNavbarRoute(
                                              builder: (_) =>
                                                  _CategoryPlaylistsPage(
                                                    music: music,
                                                    providerId: id,
                                                    category: category,
                                                    initialPlaylists: initial,
                                                    initialCursor: nextCursor,
                                                    wideLayout: wideLayout,
                                                  ),
                                            ),
                                          );
                                        },
                                  child: const Text('查看全部 ›'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),
                    if (loading && playlists.isEmpty)
                      const _PlaylistSkeleton()
                    else if (error != null && playlists.isEmpty)
                      _skeletonRetry(
                        const _PlaylistSkeleton(),
                        RetryRefreshButton(
                          tooltip: '重新加载歌单',
                          onPressed: selected == null
                              ? () => loadProvider(
                                  providerId!,
                                  forceRefresh: true,
                                )
                              : () => loadCategory(selected!),
                        ),
                      )
                    else if (playlists.isEmpty && playlistSectionTitle != null)
                      const Padding(
                        padding: EdgeInsets.only(right: 22),
                        child: EmptyStateView(
                          icon: SolarIconsOutline.playlistMinimalistic2,
                          title: '这里暂时没有歌单',
                          subtitle: '换一个分类或平台试试看',
                          framed: true,
                        ),
                      )
                    else if (playlists.isNotEmpty) ...[
                      SizedBox(
                        height:
                            190 + MediaQuery.textScalerOf(context).scale(42),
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
                              final wideLayout = widget.wideLayout;
                              final platformId = providerId == 'aggregate'
                                  ? item.provider
                                  : null;
                              return PlaylistCard(
                                width: 152,
                                playlist: item,
                                heroTag: heroTag,
                                cover: Artwork(url: item.artwork, radius: 14),
                                subtitle: _playlistSubtitle(item, platformId),
                                coverBadge: platformId == null
                                    ? null
                                    : _playlistPlatformBadge(platformId),
                                onTap: () => Navigator.of(context).push(
                                  desktopNavbarRoute(
                                    builder: (_) => PlaylistDetail(
                                      music: music,
                                      playlist: item,
                                      heroTag: heroTag,
                                      wideLayout: wideLayout,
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
                        Text(
                          rankSectionTitle!,
                          style: const TextStyle(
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
                              onAnimationStatusChanged: (status) => setState(
                                () => chartsExpanded =
                                    status.isForwardOrCompleted,
                              ),
                              style: MenuStyle(
                                elevation: const WidgetStatePropertyAll(0),
                                shape: const WidgetStatePropertyAll(
                                  RoundedRectangleBorder(),
                                ),
                                shadowColor: const WidgetStatePropertyAll(
                                  Colors.transparent,
                                ),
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
                                  button: _chartButton,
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
                                            .map(
                                              (chart) => chartChip(
                                                chart,
                                                expanded: true,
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
                                            controller: chartScrollController,
                                            scrollDirection: Axis.horizontal,
                                            child: InsetGlassRow(
                                              selectedIndex: charts.indexWhere(
                                                (item) => identical(
                                                  item,
                                                  selectedChart,
                                                ),
                                              ),
                                              children: [
                                                for (final chart in charts)
                                                  KeyedSubtree(
                                                    key: GlobalObjectKey(chart),
                                                    child: chartChip(chart),
                                                  ),
                                              ],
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
                                  InsetGlassIconButton(
                                    target: const Size.square(40),
                                    key: _chartButton,
                                    tooltip: chartsExpanded ? '收起榜单' : '更多榜单',
                                    onPressed: () {
                                      if (isMobileDevice(context)) {
                                        _showMobilePickerSheet(
                                          title: '全部榜单',
                                          chips: [
                                            for (final chart in charts)
                                              discoveryChip(
                                                selected: identical(
                                                  selectedChart,
                                                  chart,
                                                ),
                                                expanded: true,
                                                label: Text(
                                                  chart['title'] as String,
                                                ),
                                                onTap: () {
                                                  Navigator.of(context).pop();
                                                  selectChart(chart);
                                                },
                                              ),
                                          ],
                                        );
                                        return;
                                      }
                                      chartsExpanded
                                          ? controller.close()
                                          : controller.open();
                                    },
                                    icon: Icon(
                                      chartsExpanded
                                          ? SolarIconsOutline.altArrowUp
                                          : SolarIconsOutline.altArrowDown,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      if (chartLoading ||
                          (chartSongsLoading && chartSongs.isEmpty))
                        const _SectionHeaderSkeleton(showSongCount: true)
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child: _ChartMastheadCard(
                            heading: chartHeading(chartTitle!),
                            songCount: chartSongs.length,
                            covers: chartSongs
                                .take(3)
                                .map((s) => s.cover)
                                .toList(),
                            onPlay:
                                chartSongs.isNotEmpty &&
                                    music.canPlaySong(chartSongs.first)
                                ? () => music.play(
                                    chartSongs.first,
                                    songs: chartSongs,
                                  )
                                : null,
                          ),
                        ),
                      const SizedBox(height: 16),
                      if (chartLoading ||
                          (chartSongsLoading && chartSongs.isEmpty))
                        _ChartSongsSkeleton(twoColumns: twoColumns)
                      else if (chartError != null && chartSongs.isEmpty)
                        _skeletonRetry(
                          _ChartSongsSkeleton(twoColumns: twoColumns),
                          RetryRefreshButton(
                            tooltip: '重新加载榜单',
                            onPressed: selectedChart == null
                                ? () => loadCharts(providerRequest!)
                                : () => selectChart(selectedChart!),
                          ),
                        )
                      else if (chartSongs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child: EmptyStateView(
                            icon: SolarIconsOutline.ranking,
                            title: charts.isEmpty ? '暂无榜单' : '选择榜单查看歌曲',
                            subtitle: charts.isEmpty
                                ? '可以切换其他平台试试'
                                : '点击上方榜单加载歌曲',
                            framed: true,
                          ),
                        )
                      else if (!twoColumns)
                        for (final (index, song) in chartSongs.indexed)
                          Padding(
                            padding: const EdgeInsets.only(right: 22),
                            child: _ChartSongRow(
                              index: index,
                              music: music,
                              song: song,
                              showPlatform: providerId == 'aggregate',
                            ),
                          )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 22),
                          child: SongListLayout(
                            children: [
                              for (final (index, song) in chartSongs.indexed)
                                _ChartSongRow(
                                  index: index,
                                  music: music,
                                  song: song,
                                  showPlatform: providerId == 'aggregate',
                                ),
                            ],
                          ),
                        ),
                    ] else if (!loading &&
                        !categoriesLoading &&
                        error == null &&
                        chartError == null &&
                        playlists.isEmpty &&
                        playlistSectionTitle == null)
                      const Padding(
                        padding: EdgeInsets.only(right: 22),
                        child: EmptyStateView(
                          icon: SolarIconsOutline.compass,
                          title: '暂无发现内容',
                          subtitle: '换一个平台试试，或下拉刷新',
                          framed: true,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
        return Stack(
          children: [
            content,
            if (searchBar != null)
              Positioned(
                top: widget.topInset + 16,
                left: widget.leftPadding,
                right: 22,
                child: searchBar,
              ),
          ],
        );
      },
    );
  }
}

class _ChartMastheadCard extends StatelessWidget {
  const _ChartMastheadCard({
    required this.heading,
    required this.songCount,
    required this.covers,
    required this.onPlay,
  });

  final Widget heading;
  final int songCount;
  final List<String?> covers;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(silk.bgCell, silk.accent, silk.isDark ? 0.14 : 0.08)!,
            silk.bgCell,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: silk.separator, width: 0.8),
        boxShadow: silk.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xff18120c).withValues(alpha: 0.04),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            if (covers.isNotEmpty) ...[
              SizedBox(
                width: 66,
                height: 54,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (covers.length > 2)
                      Positioned(
                        left: 16,
                        top: 5,
                        child: Transform.rotate(
                          angle: 0.12,
                          child: SizedBox.square(
                            dimension: 44,
                            child: Artwork(url: covers[2], radius: 9),
                          ),
                        ),
                      ),
                    if (covers.length > 1)
                      Positioned(
                        left: 8,
                        top: 3,
                        child: Transform.rotate(
                          angle: 0.06,
                          child: SizedBox.square(
                            dimension: 48,
                            child: Artwork(url: covers[1], radius: 10),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      top: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.22),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: SizedBox.square(
                          dimension: 52,
                          child: Artwork(url: covers[0], radius: 11),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  if (songCount > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      '$songCount 首歌曲',
                      style: TextStyle(
                        color: silk.label2,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (onPlay != null) ...[
              const SizedBox(width: 10),
              GlassButton.primary(
                compact: true,
                onPressed: onPlay,
                icon: const Icon(SolarIconsBold.play, size: 15),
                label: const Text('播放榜单'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ChartSongRow extends StatelessWidget {
  const _ChartSongRow({
    required this.index,
    required this.music,
    required this.song,
    required this.showPlatform,
  });

  final int index;
  final MusicController music;
  final Song song;
  final bool showPlatform;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final top3 = index < 3;
    return QueueSongTile(
      music: music,
      song: song,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '${index + 1}'.padLeft(2, '0'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: top3 ? silk.accentText : silk.label3,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 48,
              height: 48,
              child: Artwork(url: song.cover, radius: 10),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SongDetails(song: song, showPlatform: showPlatform),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscoveryEmptyState extends StatelessWidget {
  const _DiscoveryEmptyState(this.onManagePlugins);
  final VoidCallback? onManagePlugins;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return GlassCard(
      key: const ValueKey('discovery_empty_state'),
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: AppGlass.inset(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        '发现音乐',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.actionForeground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                ExcludeSemantics(
                  child: AppGlass.insetIcon(
                    Icon(
                      SolarIconsOutline.musicNotes,
                      size: 24,
                      color: scheme.onSurfaceVariant,
                    ),
                    diameter: 52,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              '让音乐，陪伴此刻',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '留一点时间，给喜欢的旋律。',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (onManagePlugins != null) ...[
              const SizedBox(height: 18),
              GlassButton.primary(
                compact: true,
                onPressed: onManagePlugins,
                icon: const Icon(SolarIconsOutline.widgetAdd, size: 17),
                label: const Text('管理插件'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DiscoveryMoodSection extends StatelessWidget {
  const _DiscoveryMoodSection({this.singleRow = false});
  final bool singleRow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const cards = [
      _DiscoveryMoodCard(
        icon: SolarIconsOutline.moonStars,
        title: '慢一点',
        detail: '在旋律里放松',
      ),
      _DiscoveryMoodCard(
        icon: SolarIconsOutline.sun2,
        title: '专注此刻',
        detail: '让思绪找到节奏',
      ),
      _DiscoveryMoodCard(
        icon: SolarIconsOutline.walkingRound,
        title: '自在漫步',
        detail: '让音乐陪你走走',
      ),
      _DiscoveryMoodCard(
        icon: SolarIconsOutline.headphonesRound,
        title: '享受独处',
        detail: '留一刻给自己',
      ),
    ];
    final columns = singleRow ? 4 : 2;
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
        for (var i = 0; i < cards.length; i += columns) ...[
          if (i > 0) const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                for (final card in cards.getRange(i, i + columns))
                  Expanded(child: card),
              ],
            ),
          ),
        ],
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
    return GlassCard(
      radius: 18,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsIconBadge(icon: icon, size: 38, iconSize: 20, radius: 11),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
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
          ? const Icon(SolarIconsOutline.musicNote2, size: 32)
          : Image(
              frameBuilder: artworkFrame,
              image: artworkImageProvider(url!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Icon(SolarIconsOutline.musicNote2, size: 32),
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

  PluginCancellationToken? pageRequest;

  @override
  void dispose() {
    pageRequest?.cancel();
    super.dispose();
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
        cancellationToken: pageRequest = PluginCancellationToken(),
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
            return PagedScrollView(
              loading: loading,
              failed: failed,
              onLoadMore: cursor == null ? null : loadMore,
              slivers: [
                GlassSliverAppBar(title: widget.category['title'] as String),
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
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final item = playlists[index];
                      final heroTag = (playlistHeroScope, index);
                      final music = widget.music;
                      final wideLayout = widget.wideLayout;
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
                          desktopNavbarRoute(
                            builder: (_) => PlaylistDetail(
                              music: music,
                              playlist: item,
                              heroTag: heroTag,
                              wideLayout: wideLayout,
                            ),
                          ),
                        ),
                      );
                    }, childCount: playlists.length),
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
  PluginCancellationToken? loadRequest;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    loadRequest?.cancel();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (more && (loading || cursor == null)) return;
    loadRequest?.cancel();
    final ticket = loadRequest = PluginCancellationToken();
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
        cancellationToken: ticket,
        cursor: requestedCursor,
      );
      if (!mounted || ticket.isCancelled) return;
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
      if (mounted && !ticket.isCancelled) {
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
    if (!Portal.isLoggedIn) {
      final ok = await showPortalLoginDialog(context);
      if (!ok || !mounted) return;
    }
    setState(() => collecting = true);
    String? id;
    try {
      id = await widget.music.collectPlaylist(
        widget.playlist,
        trackCount: !loading && error == null && cursor == null
            ? songs.length
            : null,
      );
    } on PortalAuthRequiredException {
      if (mounted) await showPortalLoginDialog(context);
    } catch (failure) {
      if (mounted) AppErrors.report(failure, fallback: '收藏歌单失败，请重试');
    } finally {
      if (mounted) setState(() => collecting = false);
    }
    if (!mounted || id == null) return;
    _messengerKey.currentState?.showSnackBar(
      glassSnackBar(content: Text('已收藏到我的歌单')),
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
        GlassButton.primary(
          compact: true,
          icon: const Icon(SolarIconsBold.play, size: 16),
          label: const Text('播放全部'),
          onPressed: songs.isEmpty || !widget.music.canPlaySong(songs.first)
              ? null
              : () => widget.music.play(
                  songs.first,
                  songs: songs,
                  playlist: widget.isRank ? null : widget.playlist,
                  cursor: widget.isRank ? null : cursor,
                ),
        ),
        if (!widget.isRank)
          GlassButton.secondary(
            compact: true,
            onPressed: collecting || copy != null ? null : collect,
            icon: Icon(
              copy == null ? SolarIconsOutline.heart : SolarIconsBold.heart,
              size: 17,
              color: copy == null
                  ? null
                  : Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xffff6b7a)
                  : const Color(0xffd6455a),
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
        body: SafeArea(
          top: false,
          child: WidePageContent(
            wideLayout: widget.wideLayout,
            child: PagedScrollView(
              onRefresh: load,
              loading: loading && loadingMore,
              failed: error != null,
              onLoadMore: cursor == null || (loading && !loadingMore)
                  ? null
                  : () => load(more: true),
              slivers: [
                GlassSliverAppBar(title: widget.isRank ? '榜单详情' : '歌单详情'),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 36),
                  sliver: SliverList.list(
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final actionsBesideCover =
                              widget.wideLayout && constraints.maxWidth >= 480;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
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
                      else if (songs.isEmpty && error != null)
                        _skeletonRetry(
                          _PlaylistSongsSkeleton(
                            showHeader: true,
                            wideLayout: widget.wideLayout,
                          ),
                          RetryRefreshButton(
                            tooltip: widget.isRank ? '重新加载榜单' : '重新加载歌单',
                            onPressed: load,
                          ),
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
                        if (songs.isEmpty)
                          EmptyStateView(
                            icon: SolarIconsOutline.musicNotes,
                            title: widget.isRank ? '榜单里暂时没有歌曲' : '歌单里暂时没有歌曲',
                            subtitle: '去看看其他内容吧',
                            framed: true,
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
                                    child: Artwork(url: song.cover, radius: 9),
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
                              playlist: widget.isRank ? null : widget.playlist,
                              song: song,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: Artwork(url: song.cover, radius: 9),
                                ),
                                minTileHeight: 72,
                                title: SongDetails(song: song, showAlbum: true),
                              ),
                            );
                          }),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
