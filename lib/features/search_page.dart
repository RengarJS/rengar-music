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

/// Search uses real provider results; artist and album groupings are derived
/// from the returned tracks because the v3 music search protocol returns tracks.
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
    required this.tab,
    this.horizontal = false,
    this.wideLayout = false,
  });

  final int tab;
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
        for (var i = 0; i < (tab == 0 ? 4 : 7); i++)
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
      label: '正在加载${const ['综合', '单曲', '歌手', '专辑', '歌单'][tab]}搜索结果',
      child: ExcludeSemantics(
        child: KeyedSubtree(
          key: ValueKey(
            'search_skeleton_$tab${horizontal ? '_horizontal' : ''}',
          ),
          child: tab == 0
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    block(65, 20),
                    const SizedBox(height: 20),
                    songRows(),
                    const SizedBox(height: 14),
                    block(65, 20),
                    const SizedBox(height: 20),
                    cards(circle: true, compact: true),
                    const SizedBox(height: 20),
                    block(65, 20),
                    const SizedBox(height: 20),
                    cards(circle: false, compact: true),
                    const SizedBox(height: 20),
                    KeyedSubtree(
                      key: const ValueKey('search_overview_playlist_skeleton'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          block(65, 20),
                          const SizedBox(height: 20),
                          cards(circle: false, compact: true),
                        ],
                      ),
                    ),
                  ],
                )
              : tab == 1
              ? songRows()
              : cards(circle: tab == 2, compact: horizontal),
        ),
      ),
    );
  }
}

class _MusicSearchPageState extends ConsumerState<MusicSearchPage> {
  static const tabs = ['综合', '单曲', '歌手', '专辑', '歌单'];
  final FocusNode searchFocusNode = FocusNode();
  final ScrollController scrollController = ScrollController();
  final Object playlistHeroScope = Object();
  int selectedTab = 0;
  int trackPage = 0;
  int playlistPage = 0;
  int _pageGeneration = 0;
  bool _jumpingTrackPage = false;
  bool _jumpingPlaylistPage = false;
  double _slideDirection = 1;
  String? group;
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
    if (ref.read(deviceInfoProvider).isPc ||
        group != null ||
        !scrollController.hasClients ||
        scrollController.position.extentAfter >= 200) {
      return;
    }
    if (selectedTab == 1 && music.searchMoreError == null) {
      music.loadMoreSearch();
    } else if (selectedTab == 4 && music.playlistSearchMoreError == null) {
      music.loadMorePlaylistSearch();
    }
  }

  Future<void> _nextTrackPage() async {
    final generation = _pageGeneration;
    if (trackPage + 1 < music.searchPages.length) {
      setState(() => trackPage++);
    } else {
      final count = music.searchPages.length;
      await music.loadMoreSearch();
      if (!mounted ||
          generation != _pageGeneration ||
          music.searchPages.length <= count) {
        return;
      }
      setState(() => trackPage = count);
    }
    if (scrollController.hasClients) scrollController.jumpTo(0);
  }

  Future<void> _goToTrackPage(int page) async {
    if (_jumpingTrackPage || music.loadingMoreSearch || page < 0) return;
    final generation = _pageGeneration;
    if (page >= music.searchPages.length) {
      setState(() => _jumpingTrackPage = true);
      try {
        while (mounted &&
            generation == _pageGeneration &&
            page >= music.searchPages.length &&
            music.searchNextCursor != null) {
          final count = music.searchPages.length;
          await music.loadMoreSearch();
          if (music.searchPages.length <= count ||
              music.searchMoreError != null) {
            break;
          }
        }
      } finally {
        if (mounted && generation == _pageGeneration) {
          setState(() => _jumpingTrackPage = false);
        }
      }
    }
    if (!mounted ||
        generation != _pageGeneration ||
        music.searchPages.isEmpty) {
      return;
    }
    setState(() => trackPage = page.clamp(0, music.searchPages.length - 1));
    if (scrollController.hasClients) scrollController.jumpTo(0);
  }

  Future<void> _goToPlaylistPage(int page) async {
    if (_jumpingPlaylistPage || music.loadingMorePlaylistSearch || page < 0) {
      return;
    }
    final generation = _pageGeneration;
    if (page >= music.playlistSearchPages.length) {
      setState(() => _jumpingPlaylistPage = true);
      try {
        while (mounted &&
            generation == _pageGeneration &&
            page >= music.playlistSearchPages.length &&
            music.playlistSearchNextCursor != null) {
          final count = music.playlistSearchPages.length;
          await music.loadMorePlaylistSearch();
          if (music.playlistSearchPages.length <= count ||
              music.playlistSearchMoreError != null) {
            break;
          }
        }
      } finally {
        if (mounted && generation == _pageGeneration) {
          setState(() => _jumpingPlaylistPage = false);
        }
      }
    }
    if (!mounted ||
        generation != _pageGeneration ||
        music.playlistSearchPages.isEmpty) {
      return;
    }
    setState(
      () => playlistPage = page.clamp(0, music.playlistSearchPages.length - 1),
    );
    if (selectedTab == 4 && scrollController.hasClients) {
      scrollController.jumpTo(0);
    }
  }

  Widget _playlistPagination() {
    final busy = _jumpingPlaylistPage || music.loadingMorePlaylistSearch;
    final canNext =
        playlistPage + 1 < music.playlistSearchPages.length ||
        music.playlistSearchNextCursor != null;
    final total = music.playlistSearchPageEstimate;
    if (total != null && total > 0) {
      return Pagination(
        showPageJump: false,
        page: playlistPage + 1,
        totalPages: total,
        loading: busy,
        hasNext: canNext,
        nextError: music.playlistSearchMoreError != null,
        onPageChanged: (page) => _goToPlaylistPage(page - 1),
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TextButton(
          onPressed: !busy && playlistPage > 0
              ? () => _goToPlaylistPage(playlistPage - 1)
              : null,
          child: const Text('上一页'),
        ),
        Text('第 ${playlistPage + 1} 页'),
        TextButton(
          onPressed: !busy && canNext
              ? () => _goToPlaylistPage(playlistPage + 1)
              : null,
          child: busy
              ? const SizedBox(
                  width: 42,
                  height: 20,
                  child: Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: '正在加载下一页',
                      ),
                    ),
                  ),
                )
              : Text(music.playlistSearchMoreError != null ? '重试' : '下一页'),
        ),
      ],
    );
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
    _pageGeneration++;
    _jumpingTrackPage = false;
    _jumpingPlaylistPage = false;
    if (value.trim().isEmpty) {
      if (widget.controller.text.isNotEmpty) widget.controller.clear();
      if (scrollController.hasClients) scrollController.jumpTo(0);
      setState(() {
        if (selectedTab != 0) _slideDirection = -1;
        selectedTab = 0;
        group = null;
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
      trackPage = 0;
      playlistPage = 0;
      group = null;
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
    _pageGeneration++;
    _jumpingTrackPage = false;
    _jumpingPlaylistPage = false;
    final query = music.hasSearched ? music.searchQuery : null;
    music.selectProvider(id);
    setState(() {
      if (selectedTab != 0) _slideDirection = -1;
      selectedTab = 0;
      trackPage = 0;
      playlistPage = 0;
      group = null;
    });
    if (query != null) submit(query, recordHistory: false);
  }

  void showGroup(int tab, String name) {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    setState(() {
      if (selectedTab != tab) _slideDirection = tab > selectedTab ? 1 : -1;
      selectedTab = tab;
      group = name;
    });
  }

  void selectTab(int tab) {
    if (scrollController.hasClients) scrollController.jumpTo(0);
    setState(() {
      if (selectedTab != tab) _slideDirection = tab > selectedTab ? 1 : -1;
      selectedTab = tab;
      group = null;
    });
  }

  String get _trackCountLabel {
    final total = music.searchTotalEstimate;
    final loaded = music.results.length;
    if (total != null && total >= loaded) return '约 $total 首歌曲';
    if (music.searchNextCursor != null) return '已加载 $loaded 首歌曲';
    return '$loaded 首歌曲';
  }

  Iterable<String> _artistNames(Song song) => song.artist
      .split('、')
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final device = ref.watch(deviceInfoProvider);
    final isPc = device.isPc;
    final wideLayout = device.isPad || device.isPc;
    final hasSource = music.sources.any((source) => source.pluginId.isNotEmpty);
    final artists = <String, Song>{};
    final albums = <String, Song>{};
    for (final song in music.results) {
      for (final name in _artistNames(song)) {
        final existing = artists[name];
        if (existing == null ||
            ((existing.cover == null || existing.cover!.isEmpty) &&
                song.cover != null &&
                song.cover!.isNotEmpty)) {
          artists[name] = song;
        }
      }
      if (song.album.isNotEmpty) {
        albums.putIfAbsent('${song.album}\u0000${song.artist}', () => song);
      }
    }
    final groupedSongs = group == null
        ? music.results
        : music.results
              .where(
                (song) => selectedTab == 2
                    ? _artistNames(song).contains(group)
                    : '${song.album}\u0000${song.artist}' == group,
              )
              .toList();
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
                        if (hasSource && music.hasSearched) ...[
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
                                else if (music.searching && selectedTab != 4)
                                  _SearchSkeleton(
                                    tab: selectedTab,
                                    wideLayout: wideLayout,
                                  )
                                else if (music.error != null &&
                                    hasSource &&
                                    selectedTab != 4)
                                  const SizedBox.shrink()
                                else if (!hasSource || !music.hasSearched)
                                  _empty(
                                    Icons.manage_search_rounded,
                                    '发现喜欢的音乐',
                                    '输入关键词，探索歌曲与歌单。',
                                  )
                                else if (group != null) ...[
                                  Row(
                                    children: [
                                      IconButton(
                                        onPressed: () =>
                                            setState(() => group = null),
                                        icon: const Icon(
                                          Icons.arrow_back_rounded,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          selectedTab == 2
                                              ? group!
                                              : group!.split('\u0000').first,
                                          style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  _songList(
                                    groupedSongs,
                                    wideLayout: wideLayout,
                                  ),
                                ] else if (selectedTab == 0) ...[
                                  _heading('单曲', onTap: () => selectTab(1)),
                                  if (music.results.isEmpty)
                                    _smallEmpty('没有找到单曲')
                                  else ...[
                                    Text(
                                      _trackCountLabel,
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    _songList(
                                      music.results.take(6).toList(),
                                      wideLayout: wideLayout,
                                    ),
                                  ],
                                  if (artists.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    _heading('歌手', onTap: () => selectTab(2)),
                                    _cards(artists, artist: true, limit: 8),
                                  ],
                                  if (albums.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    _heading('专辑', onTap: () => selectTab(3)),
                                    _cards(albums, limit: 8),
                                  ],
                                  if (music.playlistSearching ||
                                      music.playlistResults.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    _heading('歌单', onTap: () => selectTab(4)),
                                    if (music.playlistSearching)
                                      const _SearchSkeleton(
                                        tab: 4,
                                        horizontal: true,
                                      )
                                    else
                                      _playlists(
                                        music.playlistResults.take(8).toList(),
                                      ),
                                  ],
                                ] else if (selectedTab == 1) ...[
                                  Text(
                                    _trackCountLabel,
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (music.results.isEmpty)
                                    _smallEmpty('没有找到单曲')
                                  else ...[
                                    _songList(
                                      isPc && music.searchPages.isNotEmpty
                                          ? music.searchPages[trackPage.clamp(
                                              0,
                                              music.searchPages.length - 1,
                                            )]
                                          : music.results,
                                      wideLayout: wideLayout,
                                    ),
                                    if (isPc &&
                                        (music.searchPages.length > 1 ||
                                            music.searchNextCursor != null ||
                                            music.searchMoreError != null))
                                      music.searchPageEstimate != null
                                          ? Pagination(
                                              showPageJump: false,
                                              page: trackPage + 1,
                                              totalPages:
                                                  music.searchPageEstimate!,
                                              onPageChanged: (page) =>
                                                  _goToTrackPage(page - 1),
                                              loading:
                                                  _jumpingTrackPage ||
                                                  music.loadingMoreSearch,
                                              hasNext:
                                                  trackPage + 1 <
                                                      music
                                                          .searchPages
                                                          .length ||
                                                  music.searchNextCursor !=
                                                      null,
                                              nextError:
                                                  music.searchMoreError != null,
                                            )
                                          : Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                TextButton(
                                                  onPressed:
                                                      trackPage > 0 &&
                                                          !music
                                                              .loadingMoreSearch
                                                      ? () {
                                                          setState(
                                                            () => trackPage--,
                                                          );
                                                          if (scrollController
                                                              .hasClients) {
                                                            scrollController
                                                                .jumpTo(0);
                                                          }
                                                        }
                                                      : null,
                                                  child: const Text('上一页'),
                                                ),
                                                Text('第 ${trackPage + 1} 页'),
                                                TextButton(
                                                  onPressed:
                                                      !music.loadingMoreSearch &&
                                                          (trackPage + 1 <
                                                                  music
                                                                      .searchPages
                                                                      .length ||
                                                              music.searchNextCursor !=
                                                                  null)
                                                      ? _nextTrackPage
                                                      : null,
                                                  child: music.loadingMoreSearch
                                                      ? const SizedBox(
                                                          width: 42,
                                                          height: 20,
                                                          child: Center(
                                                            child: SizedBox(
                                                              width: 16,
                                                              height: 16,
                                                              child: CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                                semanticsLabel:
                                                                    '正在加载下一页',
                                                              ),
                                                            ),
                                                          ),
                                                        )
                                                      : Text(
                                                          music.searchMoreError !=
                                                                  null
                                                              ? '重试'
                                                              : '下一页',
                                                        ),
                                                ),
                                              ],
                                            )
                                    else if (!isPc &&
                                        (music.loadingMoreSearch ||
                                            music.searchMoreError != null))
                                      Center(
                                        child: music.searchMoreError != null
                                            ? TextButton(
                                                onPressed: music.loadMoreSearch,
                                                child: const Text('加载失败，点击重试'),
                                              )
                                            : const Padding(
                                                padding: EdgeInsets.all(16),
                                                child:
                                                    CircularProgressIndicator(),
                                              ),
                                      ),
                                  ],
                                ] else if (selectedTab == 2 ||
                                    selectedTab == 3) ...[
                                  if ((selectedTab == 2 ? artists : albums)
                                      .isEmpty)
                                    _smallEmpty(
                                      '当前单曲结果中没有${tabs[selectedTab]}信息',
                                    )
                                  else
                                    _cardGrid(
                                      selectedTab == 2 ? artists : albums,
                                      artist: selectedTab == 2,
                                    ),
                                ] else ...[
                                  if (music.playlistSearching)
                                    _SearchSkeleton(
                                      tab: 4,
                                      wideLayout: wideLayout,
                                    )
                                  else if (music.playlistResults.isEmpty)
                                    _smallEmpty('没有找到歌单，或当前平台暂不支持歌单搜索')
                                  else ...[
                                    _playlistGrid(
                                      isPc &&
                                              music
                                                  .playlistSearchPages
                                                  .isNotEmpty
                                          ? music
                                                .playlistSearchPages[playlistPage
                                                .clamp(
                                                  0,
                                                  music
                                                          .playlistSearchPages
                                                          .length -
                                                      1,
                                                )]
                                          : music.playlistResults,
                                    ),
                                    if (isPc &&
                                        (music.playlistSearchPages.length > 1 ||
                                            music.playlistSearchNextCursor !=
                                                null ||
                                            music.playlistSearchMoreError !=
                                                null))
                                      _playlistPagination()
                                    else if (!isPc &&
                                        (music.loadingMorePlaylistSearch ||
                                            music.playlistSearchMoreError !=
                                                null))
                                      Center(
                                        child:
                                            music.playlistSearchMoreError !=
                                                null
                                            ? TextButton(
                                                onPressed: music
                                                    .loadMorePlaylistSearch,
                                                child: const Text('加载失败，点击重试'),
                                              )
                                            : const Padding(
                                                padding: EdgeInsets.all(16),
                                                child:
                                                    CircularProgressIndicator(),
                                              ),
                                      ),
                                  ],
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
    final scheme = Theme.of(context).colorScheme;
    final loading = music.searching || music.playlistSearching;
    return Container(
      key: const ValueKey('search_tabs'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(16),
      ),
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
                  child: DecoratedBox(
                    key: const ValueKey('search_tab_indicator'),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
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
                    child: InkWell(
                      key: ValueKey('search_tab_$index'),
                      onTap: () => selectTab(index),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            ExcludeSemantics(
                              child: Visibility(
                                visible: !loading,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: Text(
                                  tabs[index],
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: selectedTab == index
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: selectedTab == index
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                            if (loading)
                              Container(
                                key: ValueKey('search_tab_skeleton_$index'),
                                width: 26,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: scheme.onSurfaceVariant.withValues(
                                    alpha: .2,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heading(String title, {VoidCallback? onTap}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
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

  Widget _cards(Map<String, Song> items, {bool artist = false, int? limit}) {
    final entries = limit == null ? items.entries : items.entries.take(limit);
    return SizedBox(
      height: 178,
      child: MouseDraggableScroll(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final item = entries.elementAt(index);
            return InkWell(
              onTap: () => showGroup(artist ? 2 : 3, item.key),
              child: SizedBox(
                width: 128,
                child: Column(
                  crossAxisAlignment: artist
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    _artwork(
                      item.value.cover,
                      128,
                      circle: artist,
                      icon: artist ? Icons.person_rounded : Icons.album_rounded,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      artist ? item.key : item.value.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (!artist)
                      Text(
                        item.value.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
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

  Widget _cardGrid(Map<String, Song> items, {required bool artist}) {
    final entries = items.entries.toList();
    return _grid(
      count: entries.length,
      itemBuilder: (index, width) {
        final item = entries[index];
        final imageSize = artist ? width * .82 : width;
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => showGroup(artist ? 2 : 3, item.key),
          child: Column(
            crossAxisAlignment: artist
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: width,
                height: width,
                child: Center(
                  child: _artwork(
                    item.value.cover,
                    imageSize,
                    circle: artist,
                    icon: artist ? Icons.person_rounded : Icons.album_rounded,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                artist ? item.key : item.value.album,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (!artist)
                Text(
                  item.value.artist,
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
      },
    );
  }

  Widget _playlistGrid(List<PlaylistEntry> playlists) => _grid(
    count: playlists.length,
    itemBuilder: (index, width) =>
        _playlistCard(playlists[index], index, width),
  );

  Widget _playlistCard(PlaylistEntry playlist, int index, double width) {
    final heroTag = (playlistHeroScope, index);
    return PlaylistCard(
      width: width,
      playlist: playlist,
      heroTag: heroTag,
      cover: _artwork(playlist.artwork, width, icon: Icons.queue_music_rounded),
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

  Widget _playlists(List<PlaylistEntry> playlists) => SizedBox(
    height: 178,
    child: MouseDraggableScroll(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: playlists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          return _playlistCard(playlists[index], index, 128);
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
