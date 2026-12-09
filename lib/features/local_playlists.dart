import 'package:rengar_music/core/app_errors.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/features/collapsing_title_app_bar.dart';
import 'package:rengar_music/features/playlist_picker.dart' as playlist_picker;
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/recommendations.dart'
    show Artwork, PlaylistDetail;
import 'package:scroll_to_index/scroll_to_index.dart';

Future<bool> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (_) {
    if (context.mounted) {
      AppErrors.report(Exception('保存失败，请重试'));
    }
    return false;
  }
}

Future<void> editPlaylistName(
  BuildContext context,
  MusicController music, {
  LocalPlaylist? playlist,
}) async {
  await playlist_picker.editPlaylistName(context, music, playlist: playlist);
}

enum _PlaylistAction { first, up, down, last, edit, delete }

class LocalPlaylists extends StatelessWidget {
  const LocalPlaylists({
    super.key,
    required this.music,
    this.wideLayout = false,
  });
  final MusicController music;
  final bool wideLayout;

  Future<void> delete(BuildContext context, LocalPlaylist playlist) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除歌单？'),
        content: Text('将删除「${playlist.name}」及其中的歌曲记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await _run(context, () => music.deleteLocalPlaylist(playlist.id));
    }
  }

  Future<void> showActions(
    BuildContext context,
    LocalPlaylist playlist,
    Offset globalPosition,
  ) async {
    final index = music.localPlaylists.indexWhere(
      (item) => item.id == playlist.id,
    );
    if (index < 0) return;
    final isFirst = index == 0;
    final isLast = index == music.localPlaylists.length - 1;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final anchor = overlay.globalToLocal(globalPosition);
    final action = await showMenu<_PlaylistAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(anchor, anchor),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: _PlaylistAction.first,
          enabled: !isFirst,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.vertical_align_top_rounded),
              SizedBox(width: 16),
              Text('置顶'),
            ],
          ),
        ),
        PopupMenuItem(
          value: _PlaylistAction.up,
          enabled: !isFirst,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_upward_rounded),
              SizedBox(width: 16),
              Text('上移'),
            ],
          ),
        ),
        PopupMenuItem(
          value: _PlaylistAction.down,
          enabled: !isLast,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_downward_rounded),
              SizedBox(width: 16),
              Text('下移'),
            ],
          ),
        ),
        PopupMenuItem(
          value: _PlaylistAction.last,
          enabled: !isLast,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.vertical_align_bottom_rounded),
              SizedBox(width: 16),
              Text('移到最后'),
            ],
          ),
        ),
        if (!playlist.isFavorites) ...[
          const PopupMenuItem(
            value: _PlaylistAction.edit,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.edit_outlined),
                SizedBox(width: 16),
                Text('编辑'),
              ],
            ),
          ),
          const PopupMenuItem(
            value: _PlaylistAction.delete,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.delete_outline_rounded),
                SizedBox(width: 16),
                Text('删除歌单'),
              ],
            ),
          ),
        ],
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _PlaylistAction.first:
      case _PlaylistAction.up:
      case _PlaylistAction.down:
      case _PlaylistAction.last:
        final move = switch (action) {
          _PlaylistAction.first => PlaylistMove.first,
          _PlaylistAction.up => PlaylistMove.up,
          _PlaylistAction.down => PlaylistMove.down,
          _PlaylistAction.last => PlaylistMove.last,
          _ => throw StateError('无效的歌单操作'),
        };
        await _run(context, () => music.moveLocalPlaylist(playlist.id, move));
      case _PlaylistAction.edit:
        await editPlaylistName(context, music, playlist: playlist);
      case _PlaylistAction.delete:
        await delete(context, playlist);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              '我的歌单',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () => editPlaylistName(context, music),
            icon: const Icon(Icons.add_rounded),
            label: const Text('新建歌单'),
          ),
        ],
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = wideLayout
              ? math.max(1, ((constraints.maxWidth + 12) / 320).floor())
              : 1;
          final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(
            spacing: 12,
            children: music.localPlaylists
                .map(
                  (playlist) => SizedBox(
                    width: width,
                    child: Builder(
                      builder: (cardContext) => GestureDetector(
                        onLongPressStart: (details) => showActions(
                          cardContext,
                          playlist,
                          details.globalPosition,
                        ),
                        onSecondaryTapDown: (details) => showActions(
                          cardContext,
                          playlist,
                          details.globalPosition,
                        ),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Icon(
                                playlist.isFavorites
                                    ? Icons.favorite_rounded
                                    : Icons.queue_music_rounded,
                              ),
                            ),
                            title: Text(
                              playlist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: playlist.remotePlaylist == null
                                ? Text('${playlist.songs.length} 首歌曲')
                                : Text(
                                    playlist.remotePlaylist!.trackCount == null
                                        ? '歌曲数量未知'
                                        : '${playlist.remotePlaylist!.trackCount} 首歌曲',
                                  ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => playlist.remotePlaylist == null
                                    ? LocalPlaylistDetail(
                                        music: music,
                                        id: playlist.id,
                                        wideLayout: wideLayout,
                                      )
                                    : PlaylistDetail(
                                        music: music,
                                        playlist: playlist.remotePlaylist!,
                                        displayTitle: playlist.name,
                                        wideLayout: wideLayout,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          );
        },
      ),
    ],
  );
}

class LocalPlaylistDetail extends StatefulWidget {
  const LocalPlaylistDetail({
    super.key,
    required this.music,
    required this.id,
    this.wideLayout = false,
    this.focusSong,
  });
  final MusicController music;
  final String id;
  final bool wideLayout;
  final Song? focusSong;

  @override
  State<LocalPlaylistDetail> createState() => _LocalPlaylistDetailState();
}

class _LocalPlaylistDetailState extends State<LocalPlaylistDetail> {
  final _scrollController = AutoScrollController(suggestedRowHeight: 72);
  bool _focusScheduled = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleFocus(List<Song> songs) {
    final focusSong = widget.focusSong;
    if (_focusScheduled || focusSong == null) return;
    final focusIndex = songs.indexWhere((song) => sameSong(song, focusSong));
    if (focusIndex < 0) return;
    _focusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final currentPlaylist = widget.music.localPlaylists
          .where((playlist) => playlist.id == widget.id)
          .firstOrNull;
      final currentSongs = currentPlaylist?.songs ?? <Song>[];
      final currentIndex = currentSongs.indexWhere(
        (song) => sameSong(song, focusSong),
      );
      if (currentIndex >= 0) {
        _scrollController.scrollToIndex(
          currentIndex,
          preferPosition: AutoScrollPosition.middle,
        );
      }
    });
  }

  Widget _songTile(Song song, int index, {required bool wide}) => AutoScrollTag(
    key: ValueKey('playlist_${widget.id}_song_$index'),
    controller: _scrollController,
    index: index,
    child: QueueSongTile(
      music: widget.music,
      song: song,
      localPlaylistId: widget.id,
      child: ListTile(
        contentPadding: wide ? EdgeInsets.zero : null,
        leading: SizedBox(
          width: 52,
          height: 52,
          child: Artwork(url: song.cover, radius: 9),
        ),
        minTileHeight: 72,
        title: SongDetails(song: song, showAlbum: true),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.music,
    builder: (context, _) {
      final playlist = widget.music.localPlaylists
          .where((item) => item.id == widget.id)
          .firstOrNull;
      if (playlist?.remotePlaylist != null) {
        return PlaylistDetail(
          music: widget.music,
          playlist: playlist!.remotePlaylist!,
          displayTitle: playlist.name,
          wideLayout: widget.wideLayout,
        );
      }
      final songs = playlist?.songs ?? <Song>[];
      _scheduleFocus(songs);
      return MusicPageScaffold(
        music: widget.music,
        wideLayout: widget.wideLayout,
        body: SafeArea(
          top: false,
          child: WidePageContent(
            wideLayout: widget.wideLayout,
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                CollapsingTitleAppBar(title: playlist?.name ?? '歌单'),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                  sliver: SliverList.list(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '歌曲  ${songs.length}',
                              style: const TextStyle(
                                fontSize: 20,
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
                                    localPlaylistId: widget.id,
                                  ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('播放全部'),
                          ),
                        ],
                      ),
                      if (songs.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              '还没有歌曲，去搜索并添加喜欢的音乐吧。',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else if (widget.wideLayout)
                        SongListLayout(
                          children: List.generate(
                            songs.length,
                            (index) =>
                                _songTile(songs[index], index, wide: true),
                          ),
                        )
                      else
                        ...List.generate(
                          songs.length,
                          (index) =>
                              _songTile(songs[index], index, wide: false),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
