import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/recommendations.dart';

/// Search uses real provider results; artist and album groupings are derived
/// from the returned tracks because the v3 music search protocol returns tracks.
class MusicSearchPage extends StatefulWidget {
  const MusicSearchPage({
    super.key,
    required this.music,
    required this.controller,
  });

  final MusicController music;
  final TextEditingController controller;

  @override
  State<MusicSearchPage> createState() => _MusicSearchPageState();
}

class _MusicSearchPageState extends State<MusicSearchPage> {
  static const tabs = ['综合', '单曲', '歌手', '专辑', '歌单'];
  final FocusNode searchFocusNode = FocusNode();
  int selectedTab = 0;
  String? group;
  OverlayEntry? _toast;
  Timer? _toastTimer;
  MusicController get music => widget.music;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onInputChanged);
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

  @override
  void dispose() {
    _toastTimer?.cancel();
    _toast?.remove();
    _toast?.dispose();
    widget.controller.removeListener(_onInputChanged);
    searchFocusNode.dispose();
    super.dispose();
  }

  void submit(String value, {bool recordHistory = true}) {
    if (value.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!music.sources.any((source) => source.pluginId.isNotEmpty)) {
      _showSourceToast();
      return;
    }
    setState(() {
      selectedTab = 0;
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
    final shouldSearch =
        music.hasSearched && widget.controller.text.trim().isNotEmpty;
    music.selectProvider(id);
    setState(() {
      selectedTab = 0;
      group = null;
    });
    if (shouldSearch) submit(widget.controller.text, recordHistory: false);
  }

  void showGroup(int tab, String name) => setState(() {
    selectedTab = tab;
    group = name;
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasSource = music.sources.any((source) => source.pluginId.isNotEmpty);
    final artists = <String, Song>{};
    final albums = <String, Song>{};
    for (final song in music.results) {
      if (song.artist.isNotEmpty) artists.putIfAbsent(song.artist, () => song);
      if (song.album.isNotEmpty) {
        albums.putIfAbsent('${song.album}\u0000${song.artist}', () => song);
      }
    }
    final groupedSongs = group == null
        ? music.results
        : music.results
              .where(
                (song) => selectedTab == 2
                    ? song.artist == group
                    : '${song.album}\u0000${song.artist}' == group,
              )
              .toList();
    return CustomScrollView(
      key: const PageStorageKey('music-search'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          sliver: SliverList.list(
            children: [
              Row(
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
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              if (selectedTab != 0 && group == null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => selectedTab = 0),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('返回综合结果'),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (music.playbackError != null) ...[
                Card(
                  color: scheme.errorContainer,
                  child: ListTile(
                    title: Text(music.playbackError!),
                    trailing:
                        music.failedQueueIndex >= 0 &&
                            music.resolvingSong == null
                        ? TextButton(
                            onPressed: music.retryPlayback,
                            child: const Text('重试'),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (widget.controller.text.trim().isEmpty &&
                  music.searchHistory.isNotEmpty)
                _history()
              else if (music.searching)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (music.error != null && hasSource)
                _empty(
                  Icons.cloud_off_outlined,
                  music.error!,
                  '请检查网络后重试，或选择其他平台。',
                )
              else if (!hasSource || !music.hasSearched)
                _empty(Icons.manage_search_rounded, '发现喜欢的音乐', '输入关键词，探索歌曲与歌单。')
              else if (group != null) ...[
                Row(
                  children: [
                    IconButton(
                      onPressed: () => setState(() => group = null),
                      icon: const Icon(Icons.arrow_back_rounded),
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
                Text(
                  '来自当前单曲搜索结果',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
                ..._songRows(groupedSongs),
              ] else if (selectedTab == 0) ...[
                _heading('单曲', onTap: () => setState(() => selectedTab = 1)),
                if (music.results.isEmpty)
                  _smallEmpty('没有找到单曲')
                else ...[
                  Text(
                    '${music.results.length} 首歌曲',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ..._songRows(music.results.take(6).toList()),
                ],
                if (artists.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _heading('歌手', onTap: () => setState(() => selectedTab = 2)),
                  _cards(artists, artist: true, limit: 8),
                ],
                if (albums.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _heading('专辑', onTap: () => setState(() => selectedTab = 3)),
                  _cards(albums, limit: 8),
                ],
                if (music.playlistResults.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _heading('歌单', onTap: () => setState(() => selectedTab = 4)),
                  _playlists(music.playlistResults.take(8).toList()),
                ],
              ] else if (selectedTab == 1) ...[
                _heading('单曲'),
                if (music.results.isEmpty)
                  _smallEmpty('没有找到单曲')
                else
                  ..._songRows(music.results),
              ] else if (selectedTab == 2 || selectedTab == 3) ...[
                _heading(tabs[selectedTab]),
                Text(
                  '根据当前单曲结果整理',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                if ((selectedTab == 2 ? artists : albums).isEmpty)
                  _smallEmpty('当前单曲结果中没有${tabs[selectedTab]}信息')
                else
                  _cards(
                    selectedTab == 2 ? artists : albums,
                    artist: selectedTab == 2,
                  ),
              ] else ...[
                _heading('歌单'),
                if (music.playlistResults.isEmpty)
                  _smallEmpty('没有找到歌单，或当前平台暂不支持歌单搜索')
                else
                  _playlists(music.playlistResults),
              ],
            ],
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
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              song.artist.isEmpty
                  ? song.source
                  : '${song.artist} · ${song.source}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: song.duration == null
                ? null
                : Text(
                    '${song.duration!.inMinutes}:${(song.duration!.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
        ),
      )
      .toList();

  Widget _cards(Map<String, Song> items, {bool artist = false, int? limit}) {
    final entries = limit == null ? items.entries : items.entries.take(limit);
    return SizedBox(
      height: 178,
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
                    artist ? null : item.value.cover,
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
    );
  }

  Widget _playlists(List<PlaylistEntry> playlists) => SizedBox(
    height: 178,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: playlists.length,
      separatorBuilder: (_, _) => const SizedBox(width: 14),
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        return InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PlaylistDetail(music: music, playlist: playlist),
            ),
          ),
          child: SizedBox(
            width: 128,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _artwork(
                  playlist.artwork,
                  128,
                  icon: Icons.queue_music_rounded,
                ),
                const SizedBox(height: 8),
                Text(
                  playlist.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  playlist.subtitle,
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
