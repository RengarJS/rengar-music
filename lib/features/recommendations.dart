import 'package:rengar_music/core/app_errors.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/features/app_bar_back_button.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/mouse_draggable_scroll.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';

part 'recommendations_skeleton.dart';

String _playlistSubtitle(PlaylistEntry playlist, String? platformId) {
  final name = platformId;
  if (name == null) return playlist.subtitle;
  if (playlist.subtitle == name) return '';
  final suffix = ' · $name';
  return playlist.subtitle.endsWith(suffix)
      ? playlist.subtitle.substring(0, playlist.subtitle.length - suffix.length)
      : playlist.subtitle;
}

Widget _playlistPlatformBadge(String id) => Semantics(
  label: id,
  child: PlatformIcon(id: id, size: 18),
);

class Recommendations extends StatefulWidget {
  const Recommendations({
    super.key,
    required this.music,
    this.searchActive = false,
    this.searchBar,
    this.searchBarBuilder,
    this.leftPadding = 22,
    this.wideLayout = false,
  });
  final MusicController music;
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
  MusicSource? source;
  String? providerId;
  int _sourceRevision = -1;
  bool _wasAvailable = false;
  List<Map<String, dynamic>> sections = [];
  final selectedGroups = <Map<String, dynamic>, int>{};
  final playlistHeroScope = Object();
  bool loading = false;
  bool failed = false;
  int generation = 0;

  bool get available =>
      source != null &&
      widget.music.recommendationProviders.any((p) => p.id == providerId);

  @override
  void initState() {
    super.initState();
    widget.music.addListener(syncSelection);
    _applySelection(force: true, notify: false);
  }

  @override
  void didUpdateWidget(covariant Recommendations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.music != widget.music) {
      oldWidget.music.removeListener(syncSelection);
      widget.music.addListener(syncSelection);
      _applySelection(force: true, notify: false);
    } else {
      _applySelection(force: false, notify: false);
    }
  }

  @override
  void dispose() {
    widget.music.removeListener(syncSelection);
    generation++;
    super.dispose();
  }

  void syncSelection({bool force = false}) {
    if (!mounted) return;
    _applySelection(force: force, notify: true);
  }

  void _applySelection({required bool force, required bool notify}) {
    final nextSource = widget.music.selectedSource;
    final nextProvider = widget.music.selectedProvider;
    final nextRevision = widget.music.sourceRevision;
    final nextAvailable =
        nextSource != null &&
        widget.music.recommendationProviders.any((p) => p.id == nextProvider);
    if (!force &&
        identical(source, nextSource) &&
        providerId == nextProvider &&
        _sourceRevision == nextRevision &&
        _wasAvailable == nextAvailable) {
      return;
    }
    generation++;
    void update() {
      source = nextSource;
      providerId = nextProvider;
      _sourceRevision = nextRevision;
      _wasAvailable = nextAvailable;
      sections = [];
      selectedGroups.clear();
      loading = false;
      failed = false;
    }

    if (notify) {
      setState(update);
    } else {
      update();
    }
    if (available) unawaited(load(notifyStart: notify));
  }

  Future<void> load({bool refresh = false, bool notifyStart = true}) async {
    if (!available) return;
    if (refresh) widget.music.clearRecommendationCache();
    final ticket = ++generation;
    if (notifyStart) {
      setState(() {
        loading = true;
        failed = false;
      });
    } else {
      loading = true;
      failed = false;
    }
    try {
      final result = await widget.music.discover(providerId!);
      if (!mounted || ticket != generation) return;
      setState(() {
        sections = result;
        selectedGroups.clear();
        loading = false;
      });
    } catch (error) {
      if (!mounted || ticket != generation) return;
      AppErrors.report(error, fallback: '加载发现页失败');
      setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  void selectProvider(String id) {
    if (id == providerId) {
      unawaited(load(refresh: true));
    } else {
      unawaited(widget.music.selectProvider(id));
    }
  }

  List<Map<String, dynamic>> childrenOf(Map<String, dynamic> group) =>
      List<Map<String, dynamic>>.from(group['children'] as List);

  Widget renderNodes(List<Map<String, dynamic>> nodes) {
    final blocks = <Widget>[];
    for (var start = 0; start < nodes.length;) {
      final kind = nodes[start]['kind'];
      var end = start + 1;
      while (end < nodes.length && nodes[end]['kind'] == kind) {
        end++;
      }
      final items = nodes.sublist(start, end);
      if (blocks.isNotEmpty) blocks.add(const SizedBox(height: 16));
      blocks.add(switch (kind) {
        null => renderGroups(items),
        'song' => renderSongs(items),
        _ => renderCollections(items, isRank: kind == 'rank'),
      });
      start = end;
    }
    return nodes.isEmpty
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('暂无内容'),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: blocks,
          );
  }

  Widget renderGroups(List<Map<String, dynamic>> groups) {
    final index = selectedGroups[groups.first] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MouseDraggableScroll(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, group) in groups.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(group['title'] as String),
                      selected: i == index,
                      onSelected: (_) =>
                          setState(() => selectedGroups[groups.first] = i),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        KeyedSubtree(
          key: ObjectKey(groups[index]),
          child: renderNodes(childrenOf(groups[index])),
        ),
      ],
    );
  }

  Widget renderSongs(List<Map<String, dynamic>> items) {
    final songs = items
        .map((item) => Song.fromPlugin(item, sourceId: source!.id))
        .toList();
    final rows = [
      for (final song in songs)
        QueueSongTile(
          music: widget.music,
          song: song,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(
              width: 52,
              height: 52,
              child: Artwork(url: song.cover, radius: 9),
            ),
            minTileHeight: 72,
            title: SongDetails(song: song),
          ),
        ),
    ];
    return widget.wideLayout
        ? SongListLayout(children: rows)
        : Column(children: rows);
  }

  Widget renderCollections(
    List<Map<String, dynamic>> items, {
    required bool isRank,
  }) {
    final entries = items
        .map((item) => PlaylistEntry.fromPlugin(item, source!.id))
        .toList();
    return SizedBox(
      height: _discoveryCardHeight(context),
      child: MouseDraggableScroll(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final entry = entries[index];
            final platformId = providerId != entry.provider
                ? entry.provider
                : null;
            final heroTag = (playlistHeroScope, items[index]);
            return PlaylistCard(
              width: _discoveryCardWidth,
              playlist: entry,
              heroTag: heroTag,
              cover: Artwork(
                url: entry.artwork,
                fallbackIcon: isRank
                    ? Icons.leaderboard_outlined
                    : Icons.music_note_rounded,
              ),
              subtitle: _playlistSubtitle(entry, platformId),
              coverBadge: platformId == null
                  ? null
                  : _playlistPlatformBadge(platformId),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistDetail(
                    music: widget.music,
                    playlist: entry,
                    heroTag: heroTag,
                    isRank: isRank,
                    wideLayout: widget.wideLayout,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.searchActive) return const SizedBox.shrink();
    final searchBar =
        widget.searchBarBuilder?.call(selectProvider) ?? widget.searchBar;
    return RefreshIndicator(
      onRefresh: () => load(refresh: true),
      child: CustomScrollView(
        physics: const ClampingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              widget.leftPadding,
              16,
              22,
              sections.isEmpty ? 24 : 0,
            ),
            sliver: SliverList.list(
              children: [
                if (searchBar != null) ...[
                  searchBar,
                  const SizedBox(height: 24),
                ],
                if (!available)
                  _status(
                    context,
                    Icons.extension_outlined,
                    source == null ? '发现音乐' : '当前平台暂无发现内容',
                    source == null ? '导入音源后即可发现音乐。' : '请选择支持发现功能的音源平台。',
                  ),
                if (available && loading && sections.isEmpty)
                  _DiscoverySkeleton(wideLayout: widget.wideLayout),
                if (available && failed)
                  _status(
                    context,
                    Icons.cloud_off_outlined,
                    '发现页加载失败',
                    '请检查音源或网络后重试。',
                    action: () => load(refresh: true),
                    label: '重试',
                  ),
                if (available && !loading && !failed && sections.isEmpty)
                  _status(
                    context,
                    Icons.music_off_outlined,
                    '暂无发现内容',
                    '可以切换其他音源平台。',
                  ),
              ],
            ),
          ),
          if (available && sections.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(widget.leftPadding, 0, 22, 36),
              sliver: SliverList.separated(
                itemCount: sections.length,
                separatorBuilder: (_, _) => const SizedBox(height: 28),
                itemBuilder: (context, index) {
                  final section = sections[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section['title'] as String,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 14),
                      renderNodes(childrenOf(section)),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

const _discoveryCardWidth = 152.0;
double _discoveryCardHeight(BuildContext context) =>
    190 + MediaQuery.textScalerOf(context).scale(42);

bool _scrollingTowardEnd(ScrollNotification notification) =>
    (notification is ScrollUpdateNotification &&
        (notification.scrollDelta ?? 0) > 0) ||
    (notification is OverscrollNotification && notification.overscroll > 0);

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
  const Artwork({
    super.key,
    this.url,
    this.radius = 14,
    this.fallbackIcon = Icons.music_note_rounded,
  });
  final String? url;
  final double radius;
  final IconData fallbackIcon;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Container(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: url == null || url!.isEmpty
          ? Icon(fallbackIcon, size: 32)
          : Image(
              image: artworkImageProvider(url!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(fallbackIcon, size: 32),
            ),
    ),
  );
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
