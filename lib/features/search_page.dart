import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/widgets/pagination.dart';
import 'package:rengar_music/features/mouse_draggable_scroll.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';
import 'package:rengar_music/features/recommendations.dart';

class MusicSearchPage extends ConsumerStatefulWidget {
  const MusicSearchPage({
    super.key,
    required this.music,
    required this.controller,
    this.onCancel,
    this.wideLayout = false,
    this.animateEntry = false,
  });

  final MusicController music;
  final TextEditingController controller;
  final VoidCallback? onCancel;
  final bool wideLayout;
  final bool animateEntry;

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
            padding: const EdgeInsets.only(bottom: 16),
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
            final imageSize = circle && !compact ? width * .82 : width;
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
                height: 178,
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
        child: kind == 'playlist'
            ? cards(circle: false, compact: horizontal)
            : songRows(),
      ),
    );
  }
}

class _MusicSearchPageState extends ConsumerState<MusicSearchPage> {
  final FocusNode searchFocusNode = FocusNode();
  final ScrollController scrollController = ScrollController();
  final Object playlistHeroScope = Object();
  int selectedTab = 0;
  double _slideDirection = 1;
  SearchSection? get active {
    final sections = music.searchSections;
    if (sections.length == 1) return sections.first;
    return selectedTab > 0 && selectedTab <= sections.length
        ? sections[selectedTab - 1]
        : null;
  }

  OverlayEntry? _toast;
  Timer? _toastTimer;
  MusicController get music => widget.music;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onInputChanged);
    scrollController.addListener(_onScroll);
    music.loadSearchHistory();
  }

  @override
  void didUpdateWidget(covariant MusicSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onInputChanged);
      widget.controller.addListener(_onInputChanged);
    }
    if (oldWidget.music != widget.music) music.loadSearchHistory();
  }

  void _onInputChanged() => setState(() {});

  void _onScroll() {
    final section = active;
    if (section == null ||
        section.failed ||
        section.nextCursor == null ||
        ref.read(deviceInfoProvider).isPc ||
        !scrollController.hasClients ||
        scrollController.position.extentAfter >= 200) {
      return;
    }
    unawaited(music.loadSearchPage(section));
  }

  Future<void> _goToPage(SearchSection section, int page) async {
    if (section.loading || page < 0) return;
    while (page >= section.pages.length && section.nextCursor != null) {
      final before = section.pages.length;
      await music.loadSearchPage(section);
      if (!mounted || active != section || section.pages.length == before) {
        return;
      }
    }
    if (page >= section.pages.length) return;
    setState(() => section.currentPage = page);
    if (scrollController.hasClients) scrollController.jumpTo(0);
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _toast?.remove();
    _toast?.dispose();
    widget.controller.removeListener(_onInputChanged);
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
        selectedTab = 0;
      });
      music.clearSearch();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (!music.sources.any((source) => source.pluginId.isNotEmpty)) {
      _showSourceToast();
      return;
    }
    setState(() {
      if (selectedTab != 0) _slideDirection = -1;
      selectedTab = 0;
    });
    if (recordHistory) music.addSearchHistory(value);
    music.search(value);
  }

  void _showSourceToast() {
    _toastTimer?.cancel();
    _toast?.remove();
    _toast?.dispose();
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
              child: Material(
                color: scheme.inverseSurface,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 11,
                  ),
                  child: Text(
                    '请先配置音源',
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
    _toastTimer = Timer(const Duration(seconds: 2), () {
      _toast?.remove();
      _toast?.dispose();
      _toast = null;
    });
  }

  void selectPlatform(String id) {
    if (id == music.selectedProvider) return;
    final query = music.hasSearched ? music.searchQuery : null;
    music.selectProvider(id);
    setState(() {
      if (selectedTab != 0) _slideDirection = -1;
      selectedTab = 0;
    });
    if (query != null) submit(query, recordHistory: false);
  }

  void selectTab(int tab) {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    setState(() {
      if (selectedTab != tab) _slideDirection = tab > selectedTab ? 1 : -1;
      selectedTab = tab;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final device = ref.watch(deviceInfoProvider);
    final isPc = device.isPc;
    final wideLayout = device.isPad || device.isPc;
    final hasSource = music.sources.any((source) => source.pluginId.isNotEmpty);
    final section = active;
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) => Material(
            color: scheme.surface,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                widget.wideLayout ? 12 : 24,
                16,
                24,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: MusicSearchBar(
                      providers: music.searchProviders,
                      selectedProvider: music.selectedProvider,
                      onPlatformSelected: selectPlatform,
                      controller: widget.controller,
                      focusNode: searchFocusNode,
                      autofocus: true,
                      onSubmitted: submit,
                    ),
                  ),
                  TextButton(
                    onPressed:
                        widget.onCancel ?? () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SlideTransition(
            position:
                widget.animateEntry &&
                    !MediaQuery.disableAnimationsOf(context) &&
                    ModalRoute.of(context)?.animation != null
                ? Tween<Offset>(begin: const Offset(0, .05), end: Offset.zero)
                      .chain(CurveTween(curve: Curves.easeOutCubic))
                      .animate(ModalRoute.of(context)!.animation!)
                : const AlwaysStoppedAnimation(Offset.zero),
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is OverscrollNotification ||
                    notification is ScrollUpdateNotification) {
                  _onScroll();
                }
                return false;
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                key: const PageStorageKey('music-search'),
                controller: scrollController,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 32),
                    sliver: SliverList.list(
                      children: [
                        if (hasSource && music.searchSections.length > 1) ...[
                          _tabBar(),
                          const SizedBox(height: 24),
                        ],
                        ClipRect(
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
                                if (!music.hasSearched &&
                                    widget.controller.text.trim().isEmpty &&
                                    music.searchHistory.isNotEmpty)
                                  _history()
                                else if (!hasSource || !music.hasSearched)
                                  _empty(
                                    Icons.manage_search_rounded,
                                    '发现喜欢的音乐',
                                    '输入关键词，探索歌曲与歌单。',
                                  )
                                else if (music.error != null)
                                  _smallEmpty(music.error!)
                                else if (section != null)
                                  _section(section, wideLayout, isPc)
                                else
                                  for (final (index, item)
                                      in music.searchSections.indexed) ...[
                                    _heading(
                                      item.category.name,
                                      onTap: () => selectTab(index + 1),
                                    ),
                                    _section(
                                      item,
                                      wideLayout,
                                      isPc,
                                      preview: true,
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
          TextButton(
            onPressed: music.clearSearchHistory,
            child: const Text('清空'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final keyword in music.searchHistory)
            InputChip(
              label: Text(keyword, overflow: TextOverflow.ellipsis),
              onPressed: () {
                widget.controller.text = keyword;
                submit(keyword);
              },
              onDeleted: () => music.removeSearchHistory(keyword),
              deleteButtonTooltipMessage: '删除 $keyword',
            ),
        ],
      ),
    ],
  );

  Widget _tabBar() {
    final names = [
      '综合',
      for (final section in music.searchSections) section.category.name,
    ];
    return Wrap(
      key: const ValueKey('search_tabs'),
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (i, name) in names.indexed)
          ChoiceChip(
            key: ValueKey('search_tab_$i'),
            label: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            selected: selectedTab == i,
            showCheckmark: false,
            onSelected: (_) => selectTab(i),
          ),
      ],
    );
  }

  Widget _section(
    SearchSection section,
    bool wideLayout,
    bool isPc, {
    bool preview = false,
  }) {
    final category = section.category;
    if (section.pages.isEmpty) {
      if (section.failed) {
        return TextButton(
          onPressed: () => music.loadSearchPage(section),
          child: const Text('加载失败，重试'),
        );
      }
      return _SearchSkeleton(
        kind: category.kind,
        label: category.name,
        horizontal: preview,
        wideLayout: wideLayout,
      );
    }
    final items = preview
        ? section.pages.first.take(6).toList()
        : isPc
        ? section.pages[section.currentPage]
        : section.pages.expand((page) => page).toList();
    if (items.isEmpty) return _smallEmpty('暂无${category.name}结果');
    final hasNext = section.nextCursor != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (category.kind == 'song')
          _songList(
            items
                .map(
                  (item) => Song.fromPlugin(item, sourceId: section.sourceId),
                )
                .toList(),
            wideLayout: wideLayout,
          )
        else if (category.kind == 'playlist')
          _playlistResults(section, items, preview)
        else
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _artwork(
                item['cover'] as String?,
                52,
                circle: category.kind == 'artist',
                icon: switch (category.kind) {
                  'artist' => Icons.person_rounded,
                  'album' => Icons.album_rounded,
                  _ => Icons.library_music_rounded,
                },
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
        if (!preview && category.paginated && isPc && section.pageCount > 1)
          Pagination(
            page: section.currentPage + 1,
            totalPages: section.pageCount,
            showPageJump: section.total != null,
            loading: section.loading,
            hasNext: section.currentPage + 1 < section.pages.length || hasNext,
            nextError: section.failed,
            onPageChanged: (page) => _goToPage(section, page - 1),
          )
        else if (!preview && !isPc && hasNext)
          Center(
            child: section.loading
                ? const CircularProgressIndicator()
                : TextButton(
                    onPressed: () => music.loadSearchPage(section),
                    child: Text(section.failed ? '加载失败，重试' : '加载更多'),
                  ),
          ),
      ],
    );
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

  Widget _heading(String title, {VoidCallback? onTap}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
          if (onTap != null) const Icon(Icons.chevron_right_rounded),
        ],
      ),
    ),
  );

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

  Widget _grid({
    required int count,
    required Widget Function(int, double) itemBuilder,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = widget.wideLayout
          ? math.max(1, ((constraints.maxWidth + 16) / 190).floor())
          : 2;
      final width = (constraints.maxWidth - 16 * (columns - 1)) / columns;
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
    return PlaylistCard(
      width: width,
      playlist: playlist,
      heroTag: heroTag,
      cover: _artwork(playlist.artwork, width, icon: Icons.queue_music_rounded),
      coverBadge: playlist.provider == section.providerId
          ? null
          : SongPlatformBadge(id: playlist.provider),
      titleMaxLines: 1,
      titleHeight: null,
      coverSpacing: 8,
      subtitleSpacing: 0,
      showEmptySubtitle: true,
      borderRadius: 0,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistDetail(
            music: music,
            playlist: playlist,
            heroTag: heroTag,
            wideLayout: widget.wideLayout,
          ),
        ),
      ),
    );
  }

  Widget _playlists(List<PlaylistEntry> playlists, SearchSection section) =>
      SizedBox(
        height: 178,
        child: MouseDraggableScroll(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: playlists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              return _playlistCard(section, playlists[index], index, 128);
            },
          ),
        ),
      );

  Widget _artwork(
    String? url,
    double size, {
    bool circle = false,
    IconData icon = Icons.music_note_rounded,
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
              image: artworkImageProvider(url),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(icon, size: size * .38),
            ),
    ),
  );

  Widget _smallEmpty(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
  Widget _empty(IconData icon, String title, String detail) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Icon(
          icon,
          size: 42,
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .8),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}
