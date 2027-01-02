import 'package:rengar_music/features/widgets/skeleton_pulse.dart';
import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';

import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/widgets/paged_scroll_view.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:rengar_music/features/mouse_draggable_scroll.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';
import 'package:rengar_music/features/recommendations.dart';

double _cardImageSize(double width, bool insetArtist) =>
    math.max(0, insetArtist ? math.min(width * .82, width - 20) : width - 20);

class MusicSearchPage extends ConsumerStatefulWidget {
  const MusicSearchPage({
    super.key,
    required this.music,
    required this.controller,
    this.onCancel,
    this.showSearchBar = true,
    this.wideLayout = false,
    this.animateEntry = false,
    this.active = true,
  });

  final MusicController music;
  final TextEditingController controller;
  final VoidCallback? onCancel;
  final bool showSearchBar;
  final bool wideLayout;
  final bool animateEntry;
  final bool active;

  @override
  ConsumerState<MusicSearchPage> createState() => _MusicSearchPageState();
}

class _SearchSkeleton extends StatelessWidget {
  const _SearchSkeleton({
    required this.kind,
    required this.label,
    this.horizontal = false,
    this.wideLayout = false,
  });

  final String kind, label;
  final bool horizontal;
  final bool wideLayout;

  @override
  Widget build(BuildContext context) {
    Widget block(double? width, double height, {double radius = 7}) =>
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(radius),
          ),
        );

    Widget songRows() {
      final rows = [
        for (var i = 0; i < (horizontal ? 3 : 7); i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            child: Row(
              children: [
                block(52, 52, radius: 12),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(i.isEven ? 150 : 112, 14),
                      const SizedBox(height: 9),
                      block(88, 11),
                    ],
                  ),
                ),
                block(32, 11),
              ],
            ),
          ),
      ];
      return wideLayout
          ? SongListLayout(children: rows)
          : Column(children: rows);
    }

    Widget cards({required bool circle, required bool compact}) =>
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = wideLayout
                ? math.max(1, ((constraints.maxWidth + 16) / 190).floor())
                : 2;
            final width = compact
                ? 128.0
                : (constraints.maxWidth - 16 * (columns - 1)) / columns;
            final imageSize = _cardImageSize(width, circle && !compact);
            Widget card() => SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: circle
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: width,
                    height: width,
                    child: Center(
                      child: block(
                        imageSize,
                        imageSize,
                        radius: circle ? imageSize / 2 : 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  block(width * .7, 13),
                  if (!circle) ...[
                    const SizedBox(height: 7),
                    block(width * .45, 11),
                  ],
                ],
              ),
            );
            if (compact) {
              return SizedBox(
                height: 190,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxWidth: width * 3 + 28,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        card(),
                        const SizedBox(width: 14),
                        card(),
                        const SizedBox(width: 14),
                        card(),
                      ],
                    ),
                  ),
                ),
              );
            }
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 4,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 16,
                mainAxisSpacing: 20,
                mainAxisExtent: width + 62,
              ),
              itemBuilder: (_, _) => card(),
            );
          },
        );

    return Semantics(
      label: '正在加载$label搜索结果',
      child: ExcludeSemantics(
        child: const ['artist', 'album', 'playlist'].contains(kind)
            ? cards(circle: kind == 'artist', compact: horizontal)
            : songRows(),
      ),
    );
  }
}

class _MusicSearchPageState extends ConsumerState<MusicSearchPage> {
  final FocusNode searchFocusNode = FocusNode();
  late final ScrollController scrollController;
  final Object playlistHeroScope = Object();
  final _resultsKey = GlobalKey();
  Rect? _groupStart;
  Rect? _returnCard;
  double _slideDirection = 1;
  late int _searchGeneration;

  int get selectedTab {
    final count = music.searchSections.length;
    if (count <= 1) return 0;
    final tab = music.searchSelectedTab;
    return tab >= 0 && tab <= count ? tab : 0;
  }

  SearchSection? get active {
    final sections = music.searchSections;
    if (sections.length == 1) return sections.first;
    final tab = selectedTab;
    return tab > 0 && tab <= sections.length ? sections[tab - 1] : null;
  }

  OverlayEntry? _toast;
  Timer? _toastTimer;
  MusicController get music => widget.music;

  @override
  void initState() {
    super.initState();
    _searchGeneration = music.searchGeneration;
    scrollController = ScrollController(
      initialScrollOffset: music.hasSearched ? music.searchScrollOffset : 0,
    )..addListener(_onScroll);
    widget.controller.addListener(_onInputChanged);
    music.addListener(_onMusicChanged);
    music.loadSearchHistory();
  }

  @override
  void didUpdateWidget(covariant MusicSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onInputChanged);
      widget.controller.addListener(_onInputChanged);
    }
    if (oldWidget.music != widget.music) {
      oldWidget.music.removeListener(_onMusicChanged);
      widget.music.addListener(_onMusicChanged);
      _searchGeneration = music.searchGeneration;
      _groupStart = null;
      _returnCard = null;
      music.loadSearchHistory();
    }
    if (oldWidget.active != widget.active) {
      if (!widget.active) {
        _dismissToast();
        searchFocusNode.unfocus();
      } else if (widget.showSearchBar && !music.hasSearched) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.active && !music.hasSearched) {
            searchFocusNode.requestFocus();
          }
        });
      }
    }
  }

  void _onInputChanged() => setState(() {});

  void _onScroll() {
    if (!scrollController.hasClients || !widget.active) return;
    music.searchScrollOffset = scrollController.offset;
  }

  void _onMusicChanged() {
    if (!mounted) return;
    if (_searchGeneration != music.searchGeneration) {
      _searchGeneration = music.searchGeneration;
      _groupStart = null;
      _returnCard = null;
      _slideDirection = 1;
      if (scrollController.hasClients && scrollController.offset != 0) {
        scrollController.jumpTo(0);
      }
    }
    setState(() {});
  }

  void _dismissToast() {
    _toastTimer?.cancel();
    _toast?.remove();
    _toast?.dispose();
    _toast = null;
  }

  @override
  void dispose() {
    _dismissToast();
    widget.controller.removeListener(_onInputChanged);
    music.removeListener(_onMusicChanged);
    scrollController.removeListener(_onScroll);
    searchFocusNode.dispose();
    scrollController.dispose();
    super.dispose();
  }

  void submit(String value, {bool recordHistory = true}) {
    if (value.trim().isEmpty) {
      if (widget.controller.text.isNotEmpty) widget.controller.clear();
      if (scrollController.hasClients) scrollController.jumpTo(0);
      setState(() {
        if (selectedTab != 0) _slideDirection = -1;
        _groupStart = null;
        _returnCard = null;
      });
      music.clearSearch();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (!music.canSearchCurrentPlatform) {
      _showSourceToast();
      return;
    }
    if (scrollController.hasClients) scrollController.jumpTo(0);
    setState(() {
      if (selectedTab != 0) _slideDirection = -1;
      _groupStart = null;
      _returnCard = null;
    });
    if (recordHistory) music.addSearchHistory(value);
    music.search(value);
  }

  void _showSourceToast() {
    _dismissToast();
    final scheme = Theme.of(context).colorScheme;
    _toast = OverlayEntry(
      builder: (context) => Positioned(
        bottom: MediaQuery.paddingOf(context).bottom + 110,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: AppGlass(
                tint: scheme.inverseSurface,
                radius: 24,
                panel: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 11,
                  ),
                  child: Text(
                    '搜索插件未配置',
                    style: TextStyle(color: scheme.onInverseSurface),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_toast!);
    _toastTimer = Timer(const Duration(seconds: 2), _dismissToast);
  }

  void selectPlatform(String id) {
    if (id == music.selectedProvider) return;
    final query = music.hasSearched ? music.searchQuery : null;
    setState(() {
      if (selectedTab != 0) _slideDirection = -1;
      _groupStart = null;
      _returnCard = null;
    });
    music.selectProvider(id);
    if (query != null) submit(query, recordHistory: false);
  }

  void selectTab(int tab) {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    setState(() {
      final current = selectedTab;
      if (current != tab) _slideDirection = tab > current ? 1 : -1;
      music.searchGroup = null;
      _groupStart = null;
      _returnCard = null;
      music.searchSelectedTab = tab;
      music.searchScrollOffset = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final device = ref.watch(deviceInfoProvider);
    final wideLayout = device.isPad || device.isPc;
    final hasSource = (music.browsingSource?.pluginId.isNotEmpty ?? false);
    final detail = music.searchGroup;
    final showGroup =
        detail != null && music.searchSections.contains(detail.section);
    final section = showGroup ? null : active;
    final showTabs = hasSource && music.searchSections.length > 1;
    final searchHeader = LayoutBuilder(
      builder: (context, constraints) => Material(
        color: Colors.transparent,
        child: Padding(
          padding: EdgeInsets.fromLTRB(widget.wideLayout ? 16 : 24, 16, 24, 0),
          child: Row(
            children: [
              Expanded(
                child: MusicSearchBar(
                  providers: music.searchProviders,
                  selectedProvider: music.selectedProvider,
                  onPlatformSelected: selectPlatform,
                  controller: widget.controller,
                  focusNode: searchFocusNode,
                  autofocus: widget.active && !music.hasSearched,
                  onSubmitted: submit,
                ),
              ),
              const SizedBox(width: 8),
              GlassButton.secondary(
                compact: true,
                onPressed:
                    widget.onCancel ?? () => Navigator.of(context).pop(),
                label: const Text('取消'),
              ),
            ],
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: SlideTransition(
            position:
                widget.animateEntry &&
                    !MediaQuery.disableAnimationsOf(context) &&
                    ModalRoute.of(context)?.animation != null
                ? Tween<Offset>(begin: const Offset(0, .05), end: Offset.zero)
                      .chain(CurveTween(curve: Curves.easeOutCubic))
                      .animate(ModalRoute.of(context)!.animation!)
                : const AlwaysStoppedAnimation(Offset.zero),
            child: PagedScrollView(
              loading: section?.loading ?? false,
              failed: section?.failed ?? false,
              onLoadMore: section == null || section.nextCursor == null
                  ? null
                  : () => music.loadSearchPage(section),
              key: const PageStorageKey('music-search'),
              controller: scrollController,
              slivers: [
                if (widget.showSearchBar)
                  const SliverToBoxAdapter(child: SizedBox(height: 78)),
                if (showTabs)
                  const SliverToBoxAdapter(child: SizedBox(height: 56)),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 26, 20, 32),
                  sliver: SliverList.list(
                    children: [
                      ClipRect(
                        key: _resultsKey,
                        child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (currentChild, previousChildren) =>
                              Stack(
                                alignment: Alignment.topCenter,
                                children: [
                                  for (final child in previousChildren)
                                    Positioned(
                                      top: 0,
                                      left: 0,
                                      right: 0,
                                      child: IgnorePointer(
                                        child: ExcludeSemantics(
                                          child: HeroMode(
                                            enabled: false,
                                            child: child,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ?currentChild,
                                ],
                              ),
                          transitionBuilder: (child, animation) {
                            final incoming =
                                child.key ==
                                ValueKey('search_content_$selectedTab');
                            final begin = incoming
                                ? _slideDirection
                                : -_slideDirection;
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: Offset(begin * .15, 0),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: Column(
                            key: ValueKey('search_content_$selectedTab'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (widget.showSearchBar &&
                                  !music.hasSearched &&
                                  widget.controller.text.trim().isEmpty &&
                                  music.searchHistory.isNotEmpty)
                                _history()
                              else if (!hasSource || !music.hasSearched)
                                const EmptyStateView(
                                  icon: SolarIconsOutline.magnifier,
                                  title: '发现喜欢的音乐',
                                  subtitle: '输入关键词，探索歌曲、歌手与歌单',
                                )
                              else if (music.error != null)
                                EmptyStateView(
                                  icon: SolarIconsOutline.widgetAdd,
                                  title: music.error!,
                                  subtitle: '请切换搜索平台，或启用支持搜索的插件',
                                  framed: true,
                                )
                              else if (showGroup)
                                _groupDetail(wideLayout)
                              else if (section != null)
                                _section(section, wideLayout)
                              else if (music.searchSections.isEmpty)
                                const EmptyStateView(
                                  icon: SolarIconsOutline.magnifier,
                                  title: '暂无搜索结果',
                                  subtitle: '换个关键词或平台试试看',
                                )
                              else
                                for (final (index, item)
                                    in music.searchSections.indexed) ...[
                                  _section(
                                    item,
                                    wideLayout,
                                    onOpen: () => selectTab(index + 1),
                                  ),
                                  const SizedBox(height: 24),
                                ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.showSearchBar)
          Positioned(top: 0, left: 0, right: 0, child: searchHeader),
        if (showTabs)
          Positioned(
            top: widget.showSearchBar ? 82 : 4,
            left: 20,
            right: 20,
            child: _tabBar(),
          ),
      ],
    );
  }

  Widget _history() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              '历史搜索',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
          GlassButton.ghost(
            compact: true,
            onPressed: music.clearSearchHistory,
            label: const Text('清空'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final keyword in music.searchHistory)
            AppGlassChip(
              label: keyword,
              onTap: () {
                widget.controller.text = keyword;
                submit(keyword);
              },
              onDeleted: () => music.removeSearchHistory(keyword),
              deleteTooltip: '删除 $keyword',
            ),
        ],
      ),
    ],
  );

  Widget _tabBar() {
    final tabs = [
      '综合',
      for (final section in music.searchSections) section.category.name,
    ];
    final silk = context.silk;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: math.max(constraints.maxWidth, tabs.length * 52.0 + 8),
              child: AppGlass(
                key: const ValueKey('search_tabs'),
                radius: 24,
                tint: silk.frostBg,
                showRim: true,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedAlign(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment(
                              -1 + 2 * selectedTab / (tabs.length - 1),
                              0,
                            ),
                            child: FractionallySizedBox(
                              widthFactor: 1 / tabs.length,
                              heightFactor: 1,
                              child: const AppGlass.inset(
                                key: ValueKey('search_tab_indicator'),
                                luminous: true,
                                child: SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var index = 0; index < tabs.length; index++)
                            Expanded(
                              child: Semantics(
                                label: tabs[index],
                                button: true,
                                selected: selectedTab == index,
                                child: InsetGlassButton(
                                  selected: selectedTab == index,
                                  key: ValueKey('search_tab_$index'),
                                  onTap: () => selectTab(index),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      tabs[index],
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: selectedTab == index
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: selectedTab == index
                                            ? silk.accentText
                                            : silk.label2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(
    SearchSection section,
    bool wideLayout, {
    VoidCallback? onOpen,
  }) {
    final category = section.category;
    final preview = onOpen != null;
    Widget withHeading(Widget content, {List<Song>? songs}) {
      if (!preview && songs == null) return content;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                Expanded(child: _heading(category.name, onTap: onOpen)),
                if (songs != null) _playAll(songs),
              ],
            ),
          ),
          content,
        ],
      );
    }

    if (category.fromSongs) {
      section = music.searchSections.firstWhere(
        (s) => s.category.type == 'song',
      );
    }
    if (section.pages.isEmpty) {
      final skeleton = _SearchSkeleton(
        kind: category.kind,
        label: category.name,
        horizontal: preview,
        wideLayout: wideLayout,
      );
      if (!section.failed) return withHeading(skeleton);
      return withHeading(
        Stack(
          alignment: Alignment.center,
          children: [
            ExcludeSemantics(
              child: IgnorePointer(child: Opacity(opacity: 0, child: skeleton)),
            ),
            RetryRefreshButton(
              tooltip: '重新加载${category.name}',
              onPressed: () => music.loadSearchPage(section),
            ),
          ],
        ),
      );
    }
    final artist = category.kind == 'artist';
    final all = section.pages.expand((page) => page);
    final results = category.fromSongs
        ? _groups(all, artist)
        : preview
        ? section.pages.first
        : all;
    final items = (preview ? results.take(6) : results).toList();
    if (items.isEmpty) {
      final icon = switch (category.kind) {
        'song' => SolarIconsOutline.musicNote2,
        'artist' => SolarIconsOutline.userRounded,
        'album' => SolarIconsOutline.vinyl,
        'playlist' => SolarIconsOutline.playlistMinimalistic2,
        _ => SolarIconsOutline.magnifier,
      };
      return withHeading(
        preview
            ? EmptyStateView.compact(
                icon: icon,
                title: '暂无${category.name}结果',
                subtitle: '换个关键词或平台试试',
              )
            : EmptyStateView(
                icon: icon,
                title: '暂无${category.name}结果',
                subtitle: '换个关键词或切换平台试试看',
              ),
      );
    }
    if (category.kind == 'song') {
      final songs = [
        for (final item in items) music.dataSong(item, section.sourceId),
      ];
      return withHeading(
        _songList(songs, wideLayout: wideLayout),
        songs: songs,
      );
    }
    return withHeading(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (category.kind == 'playlist')
            _playlistResults(section, items, preview)
          else if (artist || category.kind == 'album')
            _cards(items, preview, artist, section, category.fromSongs)
          else
            for (final item in items)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  minTileHeight: 72,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  leading: _artwork(
                    item['cover'] as String?,
                    52,
                    icon: SolarIconsOutline.musicNote2,
                  ),
                  title: Text(
                    item['title'] as String,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: item['subtitle'] == null
                      ? null
                      : Text(
                          item['subtitle'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
              ),
        ],
      ),
    );
  }

  Iterable<Map<String, dynamic>> _groups(
    Iterable<Map<String, dynamic>> songs,
    bool artist,
  ) {
    final groups = <(String, String), Map<String, dynamic>>{};
    for (final song in songs) {
      final names = (song['artists'] as List? ?? [])
          .cast<String>()
          .map((n) => n.trim())
          .toSet();
      final subtitle = artist ? '' : names.join('、');
      for (final title
          in artist ? names : [(song['album'] as String? ?? '').trim()]) {
        if (title.isEmpty) continue;
        final group = groups.putIfAbsent(
          (title, subtitle),
          () => {
            'title': title,
            if (subtitle.isNotEmpty) 'subtitle': subtitle,
            'songs': <Map<String, dynamic>>[],
          },
        );
        group['cover'] ??= song['cover'];
        (group['songs'] as List).add(song);
      }
    }
    return groups.values;
  }

  Widget _groupDetail(bool wideLayout) {
    final group = music.searchGroup!;
    final start = _groupStart;
    return TweenAnimationBuilder<double>(
      tween: Tween(
        begin: start == null ? 1.0 : 0.0,
        end: _returnCard == null ? 1.0 : 0.0,
      ),
      onEnd: () {
        if (_returnCard == null || music.searchGroup != group) return;
        setState(() {
          music.searchGroup = null;
          _groupStart = null;
          _returnCard = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scrollController.hasClients) {
            scrollController.jumpTo(
              group.offset.clamp(
                0.0,
                scrollController.position.maxScrollExtent,
              ),
            );
          }
        });
      },
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      child: _songList(group.songs, wideLayout: wideLayout),
      builder: (context, t, child) {
        final target =
            _returnCard ?? start ?? const Rect.fromLTWH(48, 4, 40, 40);
        final imageSize = _cardImageSize(
          target.width,
          group.artist && (_returnCard != null || !group.preview),
        );
        final avatar = Rect.lerp(
          target.deflate((target.width - imageSize) / 2),
          const Rect.fromLTWH(48, 4, 40, 40),
          t,
        )!;
        final left =
            (1 - t) * (group.artist ? target.center.dx : target.left) + t * 100;
        return Stack(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: double.infinity,
                minHeight: math.max(0, avatar.bottom + 40),
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: 64),
                child: Opacity(opacity: t, child: child),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: InsetGlassIconButton(
                tooltip: group.artist ? '返回歌手列表' : '返回专辑列表',
                icon: Icon(SolarIconsOutline.arrowLeft),
                onPressed: () {
                  if (_returnCard != null) return;
                  final box =
                      _resultsKey.currentContext!.findRenderObject()
                          as RenderBox;
                  final (columns, width) = _gridSize(box.size.width);
                  final center = Offset(
                    (group.index % columns) * (width + 16) + width / 2,
                    (group.index ~/ columns) * (width + 82) +
                        width / 2 -
                        group.offset,
                  );
                  setState(
                    () => _returnCard = Rect.fromCenter(
                      center: center,
                      width: width,
                      height: width,
                    ),
                  );
                },
              ),
            ),
            Positioned.fromRect(
              rect: avatar,
              child: _artwork(
                group.cover,
                avatar.width,
                circle: group.artist,
                icon: group.artist
                    ? SolarIconsOutline.userRounded
                    : SolarIconsOutline.vinyl,
              ),
            ),
            Positioned(
              left: left,
              right: 120 * t,
              top: (1 - t) * (target.bottom + 8) + t * 12,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionalTranslation(
                  translation: Offset(group.artist ? (t - 1) / 2 : 0, 0),
                  child: Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16 - 2 * t,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: IgnorePointer(
                ignoring: t < 1,
                child: Opacity(
                  opacity: t,
                  child: SizedBox(
                    width: 112,
                    height: 48,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: _playAll(group.songs),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _cards(
    List<Map<String, dynamic>> items,
    bool preview,
    bool artist,
    SearchSection section,
    bool grouped,
  ) {
    Widget card(int index, double width) {
      final item = items[index];
      final title = item['title'] as String;
      final songs = grouped ? item['songs'] : null;
      final content = Ink(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: artist
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            SizedBox.square(
              dimension: width,
              child: Center(
                child: _artwork(
                  item['cover'] as String?,
                  _cardImageSize(width, artist && !preview),
                  circle: artist,
                  icon: artist
                      ? SolarIconsOutline.userRounded
                      : SolarIconsOutline.vinyl,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (item['subtitle'] case final String subtitle)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      );
      if (songs is! List<Map<String, dynamic>>) return content;
      List<Song> tracks() => [
        for (final song in songs) music.dataSong(song, section.sourceId),
      ];
      return Builder(
        builder: (cardContext) => InkWell(
          hoverColor: Colors.transparent,
          onTap: () {
            final box = cardContext.findRenderObject() as RenderBox;
            final offset = scrollController.offset;
            final origin =
                box.localToGlobal(
                  Offset.zero,
                  ancestor: _resultsKey.currentContext!.findRenderObject(),
                ) -
                Offset(0, offset);

            final start = Rect.fromCenter(
              center: origin + Offset(width / 2, width / 2),
              width: width,
              height: width,
            );
            scrollController.jumpTo(0);
            setState(() {
              music.searchSelectedTab =
                  music.searchSections.indexWhere(
                    (s) =>
                        s.category.fromSongs &&
                        s.category.kind == (artist ? 'artist' : 'album'),
                  ) +
                  1;
              music.searchScrollOffset = 0;
              _returnCard = null;
              _groupStart = start;
              music.searchGroup = SearchGroupSelection(
                artist: artist,
                preview: preview,
                name: title,
                cover: item['cover'] as String?,
                songs: tracks(),
                index: index,
                offset: preview ? 0.0 : offset,
                section: section,
              );
            });
          },
          child: content,
        ),
      );
    }

    return preview
        ? _strip(items.length, card)
        : _grid(count: items.length, itemBuilder: card);
  }

  Widget _playlistResults(
    SearchSection section,
    List<Map<String, dynamic>> items,
    bool preview,
  ) {
    final lists = items
        .map((item) => PlaylistEntry.fromPlugin(item, section.sourceId))
        .toList();
    return preview ? _playlists(lists, section) : _playlistGrid(lists, section);
  }

  Widget _playAll(List<Song> songs) =>
      songs.isEmpty || !music.canPlaySong(songs.first)
      ? const SizedBox.shrink()
      : AppGlass.inset(
          child: TextButton.icon(
            icon: const Icon(SolarIconsBold.play, size: 18),
            label: const Text('播放全部'),
            onPressed: () => music.play(songs.first, songs: songs),
          ),
        );

  Widget _heading(String title, {VoidCallback? onTap}) {
    final label = Text(
      title,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
    );
    if (onTap == null) return label;
    return Align(
      alignment: Alignment.centerLeft,
      child: AppGlass.inset(
        child: InsetGlassButton(
          selected: true,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: label),
                const Icon(SolarIconsOutline.altArrowRight, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _songRows(List<Song> songs) => songs
      .map(
        (song) => QueueSongTile(
          music: music,
          song: song,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: _artwork(song.cover, 52),
            minTileHeight: 72,
            title: SongDetails(song: song),
          ),
        ),
      )
      .toList();

  Widget _songList(List<Song> songs, {required bool wideLayout}) {
    final rows = _songRows(songs);
    return wideLayout ? SongListLayout(children: rows) : Column(children: rows);
  }

  (int, double) _gridSize(double available) {
    final columns = widget.wideLayout
        ? math.max(1, ((available + 16) / 190).floor())
        : 2;
    final width = (available - 16 * (columns - 1)) / columns;
    return (columns, width);
  }

  Widget _grid({
    required int count,
    required Widget Function(int, double) itemBuilder,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final (columns, width) = _gridSize(constraints.maxWidth);
      return GridView.builder(
        key: const ValueKey('search_result_grid'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: count,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 16,
          mainAxisSpacing: 20,
          mainAxisExtent: width + 62,
        ),
        itemBuilder: (context, index) => itemBuilder(index, width),
      );
    },
  );

  Widget _playlistGrid(List<PlaylistEntry> playlists, SearchSection section) =>
      _grid(
        count: playlists.length,
        itemBuilder: (index, width) =>
            _playlistCard(section, playlists[index], index, width),
      );

  Widget _playlistCard(
    SearchSection section,
    PlaylistEntry playlist,
    int index,
    double width,
  ) {
    final heroTag = (playlistHeroScope, section, index);
    final wideLayout = widget.wideLayout;
    return PlaylistCard(
      width: width,
      playlist: playlist,
      heroTag: heroTag,
      cover: _artwork(
        playlist.artwork,
        width,
        icon: SolarIconsOutline.playlistMinimalistic2,
      ),
      coverBadge: playlist.provider == section.providerId
          ? null
          : SongPlatformBadge(id: playlist.provider),
      titleMaxLines: 1,
      titleHeight: null,
      coverSpacing: 8,
      subtitleSpacing: 0,
      showEmptySubtitle: true,
      onTap: () => Navigator.of(context).push(
        desktopNavbarRoute(
          builder: (_) => PlaylistDetail(
            music: music,
            playlist: playlist,
            heroTag: heroTag,
            wideLayout: wideLayout,
          ),
        ),
      ),
    );
  }

  Widget _playlists(List<PlaylistEntry> playlists, SearchSection section) =>
      _strip(
        playlists.length,
        (index, width) =>
            _playlistCard(section, playlists[index], index, width),
      );

  Widget _strip(int count, Widget Function(int, double) card) => SizedBox(
    height: 190,
    child: MouseDraggableScroll(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          return card(index, 128);
        },
      ),
    ),
  );

  Widget _artwork(
    String? url,
    double size, {
    bool circle = false,
    IconData icon = SolarIconsOutline.musicNote2,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(circle ? size / 2 : 12),
    child: Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: url == null || url.isEmpty
          ? Icon(
              icon,
              size: size * .38,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            )
          : Image(
              frameBuilder: artworkFrame,
              image: artworkImageProvider(url),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(icon, size: size * .38),
            ),
    ),
  );
}
