import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';

class Recommendations extends StatefulWidget {
  const Recommendations({
    super.key,
    required this.music,
    this.searchBar,
    required this.openSources,
  });
  final MusicController music;
  final Widget? searchBar;
  final VoidCallback openSources;

  @override
  State<Recommendations> createState() => _RecommendationsState();
}

class _RecommendationsState extends State<Recommendations> {
  String? providerId, sourceId, cursor, chartTitle;
  List<Map<String, dynamic>> categories = [];
  Map<String, dynamic>? selected;
  List<PlaylistEntry> playlists = [];
  List<Song> chartSongs = [];
  bool loading = false, chartLoading = false, started = false;
  String? error, chartError;
  int providerGeneration = 0, listGeneration = 0;
  static const accent = Color(0xffff334b);

  Future<void> loadProvider(String id) async {
    final ticket = ++providerGeneration;
    ++listGeneration;
    setState(() {
      providerId = id;
      started = true;
      loading = true;
      chartLoading = true;
      error = null;
      chartError = null;
      categories = [];
      selected = null;
      playlists = [];
      chartSongs = [];
      chartTitle = null;
      cursor = null;
    });
    unawaited(loadChart(id, ticket));
    try {
      final items = await widget.music.recommendationCategories(id);
      if (!mounted || ticket != providerGeneration) return;
      final valid = items
          .where((item) => item['ref'] is Map && item['title'] is String)
          .toList();
      if (valid.isEmpty) {
        setState(() {
          loading = false;
        });
        return;
      }
      // This plugin exposes its QQ recommendation feed as the "热门" category.
      // Its newest sort is a plugin-specific ResourceRef.data extension.
      final source = widget.music.sources
          .where((s) => s.id == sourceId)
          .firstOrNull;
      if (source?.pluginId == 'local.linglan-source' && id == 'tx') {
        final hotIndex = valid.indexWhere(
          (item) => (item['ref'] as Map)['id'] == 'hot',
        );
        if (hotIndex >= 0) {
          final original = valid[hotIndex];
          valid[hotIndex] = {...original, 'title': '推荐'};
          final hottest = valid.indexWhere(
            (item) => (item['ref'] as Map)['id'] == 'hotrank',
          );
          if (hottest >= 0) valid[hottest] = {...valid[hottest], 'title': '最热'};
          final ref = Map<String, dynamic>.from(original['ref'] as Map);
          valid.insert(hottest >= 0 ? hottest + 1 : hotIndex + 1, {
            'title': '最新',
            'ref': {
              ...ref,
              'data': {'sortId': 'newest'},
            },
          });
        }
      }
      setState(() {
        categories = valid;
        selected = valid.first;
      });
      await loadCategory(valid.first);
    } catch (_) {
      if (mounted && ticket == providerGeneration) {
        setState(() {
          loading = false;
          error = '加载歌单分类失败，请检查网络后重试';
        });
      }
    }
  }

  Future<void> loadChart(String id, int ticket) async {
    try {
      final chart = await widget.music.recommendationChart(id);
      if (!mounted || ticket != providerGeneration) return;
      setState(() {
        chartTitle = chart?.$1;
        chartSongs = chart?.$2 ?? [];
        chartLoading = false;
      });
    } catch (_) {
      if (mounted && ticket == providerGeneration) {
        setState(() {
          chartLoading = false;
          chartError = '暂时无法加载榜单';
        });
      }
    }
  }

  Future<void> loadCategory(
    Map<String, dynamic> category, {
    bool more = false,
  }) async {
    final ticket = ++listGeneration;
    final next = more ? cursor : null;
    setState(() {
      selected = category;
      loading = true;
      error = null;
      if (!more) {
        playlists = [];
        cursor = null;
      }
    });
    try {
      final (items, nextCursor) = await widget.music.recommendationPlaylists(
        providerId!,
        Map<String, dynamic>.from(category['ref'] as Map),
        cursor: next,
      );
      if (!mounted || ticket != listGeneration) return;
      setState(() {
        playlists = more ? [...playlists, ...items] : items;
        cursor = nextCursor;
        loading = false;
      });
    } catch (_) {
      if (mounted && ticket == listGeneration) {
        setState(() {
          loading = false;
          error = '加载歌单失败，请检查网络后重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final active = music.sources
        .where((s) => s.pluginId.isNotEmpty)
        .firstOrNull;
    if (sourceId != active?.id) {
      sourceId = active?.id;
      providerGeneration++;
      listGeneration++;
      started = false;
      loading = false;
      chartLoading = false;
      error = null;
      chartError = null;
      playlists = [];
      chartSongs = [];
      categories = [];
      selected = null;
      providerId = null;
      cursor = null;
      chartTitle = null;
    }
    final scheme = Theme.of(context).colorScheme;
    final providers = music.recommendationProviders;
    final currentProvider = providers
        .where((p) => p.id == providerId)
        .firstOrNull;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(22, 16, 0, 36),
          sliver: SliverList.list(
            children: [
              if (widget.searchBar != null)
                Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: widget.searchBar!,
                ),
              const SizedBox(height: 27),
              Padding(
                padding: const EdgeInsets.only(right: 22),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Expanded(
                      child: Text(
                        '精选',
                        style: TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    if (providers.isNotEmpty)
                      PopupMenuButton<String>(
                        tooltip: '切换推荐平台',
                        onSelected: loadProvider,
                        itemBuilder: (_) => providers
                            .map(
                              (p) => PopupMenuItem(
                                value: p.id,
                                child: Text(p.name),
                              ),
                            )
                            .toList(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                currentProvider?.name ?? '选择平台',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 21),
              if (categories.isNotEmpty) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ...categories.map(
                        (category) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Material(
                            color: identical(selected, category)
                                ? accent
                                : scheme.surfaceContainerHighest.withValues(
                                    alpha: .65,
                                  ),
                            borderRadius: BorderRadius.circular(28),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(28),
                              onTap: () => loadCategory(category),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 19,
                                  vertical: 10,
                                ),
                                child: Text(
                                  '${category['title']}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: identical(selected, category)
                                        ? Colors.white
                                        : scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                    ],
                  ),
                ),
                const SizedBox(height: 27),
              ],
              if (providers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: _status(
                    context,
                    Icons.extension_outlined,
                    active == null ? '连接音源，开启发现' : '当前音源暂无歌单能力',
                    active == null
                        ? '导入支持歌单的澜音插件，浏览来自不同平台的音乐。'
                        : '试试导入支持歌单的插件。',
                    action: widget.openSources,
                    label: '管理音源',
                  ),
                )
              else if (!started)
                Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: _status(
                    context,
                    Icons.auto_awesome_rounded,
                    '发现更多好音乐',
                    '选择音乐平台，加载推荐歌单和榜单。',
                    action: () => loadProvider(
                      providers.where((p) => p.id == 'tx').firstOrNull?.id ??
                          providers.first.id,
                    ),
                    label: '开始发现',
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          selected == null || selected!['title'] == '推荐'
                              ? '推荐歌单'
                              : '${selected!['title']}歌单',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (providerId != null)
                        IconButton(
                          tooltip: '刷新推荐',
                          onPressed: () => loadProvider(providerId!),
                          icon: const Icon(Icons.refresh_rounded, size: 21),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (loading && playlists.isEmpty)
                  const SizedBox(
                    height: 160,
                    child: Center(child: CircularProgressIndicator()),
                  )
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
                    height: 190 + MediaQuery.textScalerOf(context).scale(42),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 22),
                      itemCount: playlists.length + (cursor == null ? 0 : 1),
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        if (index == playlists.length) {
                          return SizedBox(
                            width: 100,
                            child: Center(
                              child: TextButton(
                                onPressed: loading
                                    ? null
                                    : () => loadCategory(selected!, more: true),
                                child: Text(
                                  loading
                                      ? '加载中…'
                                      : error == null
                                      ? '加载更多'
                                      : '重试',
                                ),
                              ),
                            ),
                          );
                        }
                        final item = playlists[index];
                        return SizedBox(
                          width: 152,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PlaylistDetail(
                                  music: music,
                                  playlist: item,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 152,
                                  height: 152,
                                  child: Artwork(url: item.artwork, radius: 14),
                                ),
                                const SizedBox(height: 9),
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                  ),
                                ),
                                if (item.subtitle.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      item.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          chartTitle == null
                              ? '${currentProvider?.name ?? '平台'}热门歌曲'
                              : '${currentProvider?.name ?? '平台'} · $chartTitle',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (chartSongs.isNotEmpty)
                        IconButton.filledTonal(
                          tooltip: '播放榜单',
                          onPressed: () =>
                              music.play(chartSongs.first, songs: chartSongs),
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
                if (chartLoading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (chartError != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 22),
                    child: _status(
                      context,
                      Icons.leaderboard_outlined,
                      chartError!,
                      '平台可能暂未提供榜单，或网络暂不可用。',
                      action: () {
                        setState(() {
                          chartLoading = true;
                          chartError = null;
                        });
                        loadChart(providerId!, providerGeneration);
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
                      '暂无榜单歌曲',
                      '可以切换其他平台试试。',
                    ),
                  )
                else
                  ...chartSongs.map(
                    (song) => Padding(
                      padding: const EdgeInsets.only(right: 22),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: SizedBox(
                          width: 54,
                          height: 54,
                          child: Artwork(url: song.cover, radius: 9),
                        ),
                        title: Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: identical(music.resolvingSong, song)
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : song.duration == null
                            ? const Icon(Icons.play_arrow_rounded)
                            : Text(
                                _formatDuration(song.duration!),
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                        onTap: () => music.play(song, songs: chartSongs),
                      ),
                    ),
                  ),
                if (music.playbackError != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 22),
                    child: TextButton(
                      onPressed: () =>
                          music.playQueueIndex(music.failedQueueIndex),
                      child: Text('${music.playbackError} · 重试'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

String _formatDuration(Duration duration) =>
    '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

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
          : Image.network(
              url!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.music_note_rounded, size: 32),
            ),
    ),
  );
}

class PlaylistDetail extends StatefulWidget {
  const PlaylistDetail({
    super.key,
    required this.music,
    required this.playlist,
  });
  final MusicController music;
  final PlaylistEntry playlist;
  @override
  State<PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<PlaylistDetail> {
  List<Song> songs = [];
  String? cursor, error;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final (items, next) = await widget.music.playlistSongs(
        widget.playlist,
        cursor: more ? cursor : null,
      );
      if (!mounted) return;
      setState(() {
        songs = more ? [...songs, ...items] : items;
        cursor = next;
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          error = '歌单加载失败，请检查音源或网络';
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
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('歌单详情')),
        body: SafeArea(
          child: CustomScrollView(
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
                          child: Artwork(url: widget.playlist.artwork),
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
                                ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('播放全部'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (loading && songs.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (songs.isEmpty && error == null)
                      _status(
                        context,
                        Icons.music_off_outlined,
                        '歌单里暂时没有歌曲',
                        '试试其他歌单吧。',
                      )
                    else
                      ...songs.asMap().entries.map((entry) {
                        final song = entry.value;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: SizedBox(
                            width: 32,
                            child: Text(
                              '${entry.key + 1}',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              song.artist,
                              song.album,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: identical(widget.music.resolvingSong, song)
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.play_circle_outline_rounded),
                          onTap: () => widget.music.play(song, songs: songs),
                        );
                      }),
                    if (widget.music.playbackError != null)
                      TextButton(
                        onPressed: () => widget.music.playQueueIndex(
                          widget.music.failedQueueIndex,
                        ),
                        child: Text('${widget.music.playbackError} · 重试'),
                      ),
                    if (error != null)
                      TextButton(
                        onPressed: () => load(more: songs.isNotEmpty),
                        child: Text('$error · 重试'),
                      ),
                    if (cursor != null && error == null)
                      Center(
                        child: TextButton(
                          onPressed: loading ? null : () => load(more: true),
                          child: Text(loading ? '加载中…' : '加载更多歌曲'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
