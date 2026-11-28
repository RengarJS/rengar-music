import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/recommendations.dart';

/// Search uses real provider results; artist and album groupings are derived
/// from the returned tracks because the v3 music search protocol returns tracks.
class MusicSearchPage extends StatefulWidget {
  const MusicSearchPage({
    super.key,
    required this.music,
    required this.controller,
    required this.openSources,
  });

  final MusicController music;
  final TextEditingController controller;
  final VoidCallback openSources;

  @override
  State<MusicSearchPage> createState() => _MusicSearchPageState();
}

class _MusicSearchPageState extends State<MusicSearchPage> {
  static const accent = Color(0xffff334b);
  static const tabs = ['综合', '单曲', '歌手', '专辑', '歌单'];
  int selectedTab = 0;
  String? group;
  MusicController get music => widget.music;

  void submit(String value) {
    if (value.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      selectedTab = 0;
      group = null;
    });
    music.search(value);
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
    if (shouldSearch) submit(widget.controller.text);
  }

  void showGroup(int tab, String name) => setState(() {
    selectedTab = tab;
    group = name;
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                    child: TextField(
                      controller: widget.controller,
                      textInputAction: TextInputAction.search,
                      onSubmitted: submit,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: '搜索歌曲、歌手或歌单',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: widget.controller.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清除',
                                onPressed: () {
                                  widget.controller.clear();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.cancel_rounded),
                              ),
                        filled: true,
                        fillColor: scheme.surfaceContainerHighest.withValues(
                          alpha: .65,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => submit(widget.controller.text),
                    child: const Text(
                      '搜索',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Text(
                    '搜索平台',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  if (music.searchProviders.isNotEmpty)
                    Text(
                      music.searchProviders
                              .where((p) => p.id == music.selectedProvider)
                              .firstOrNull
                              ?.name ??
                          '',
                      style: const TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (music.searchProviders.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.openSources,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('添加音源'),
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: music.searchProviders.map((provider) {
                      final selected = provider.id == music.selectedProvider;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: selected,
                          showCheckmark: false,
                          avatar: provider.id == 'mix'
                              ? (selected
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 17,
                                        color: Colors.white,
                                      )
                                    : null)
                              : PlatformIcon(id: provider.id, size: 18),
                          label: Text(provider.name),
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : scheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                          selectedColor: accent,
                          backgroundColor: scheme.surfaceContainerHighest
                              .withValues(alpha: .55),
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                          onSelected: (_) => selectPlatform(provider.id),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: List.generate(
                    tabs.length,
                    (index) => Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () => setState(() {
                          selectedTab = index;
                          group = null;
                        }),
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: selectedTab == index
                                ? scheme.surface
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            tabs[index],
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: selectedTab == index
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: selectedTab == index
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 26),
              if (music.playbackError != null) ...[
                Card(
                  color: scheme.errorContainer,
                  child: ListTile(
                    title: Text(music.playbackError!),
                    trailing:
                        music.failedQueueIndex >= 0 &&
                            music.resolvingSong == null
                        ? TextButton(
                            onPressed: () =>
                                music.playQueueIndex(music.failedQueueIndex),
                            child: const Text('重试'),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (music.searching)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (music.error != null)
                _empty(
                  Icons.cloud_off_outlined,
                  music.error!,
                  music.sources.isEmpty ? '先导入可搜索的澜音插件。' : '请检查网络后重试，或选择其他平台。',
                  action: music.sources.isEmpty ? widget.openSources : null,
                )
              else if (!music.hasSearched)
                _empty(
                  Icons.manage_search_rounded,
                  '发现喜欢的音乐',
                  music.sources.isEmpty ? '先导入澜音插件，再开始搜索。' : '输入关键词，探索歌曲与歌单。',
                  action: music.sources.isEmpty ? widget.openSources : null,
                )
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
                  ..._songRows(
                    music.results.take(6).toList(),
                    queue: music.results,
                  ),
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

  List<Widget> _songRows(List<Song> songs, {List<Song>? queue}) => songs
      .map(
        (song) => ListTile(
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
          trailing: identical(music.resolvingSong, song)
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : song.duration == null
              ? const Icon(Icons.play_arrow_rounded)
              : Text(
                  '${song.duration!.inMinutes}:${(song.duration!.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
          onTap: () => music.play(song, songs: queue ?? songs),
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
          : Image.network(
              url,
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
  Widget _empty(
    IconData icon,
    String title,
    String detail, {
    VoidCallback? action,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        Icon(icon, size: 42, color: accent.withValues(alpha: .8)),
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
        if (action != null)
          TextButton(onPressed: action, child: const Text('前往音源')),
      ],
    ),
  );
}
