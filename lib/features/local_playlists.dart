import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/sheet_header.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/features/collapsing_title_app_bar.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/recommendations.dart' show Artwork;

Future<bool> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
    }
    return false;
  }
}

Future<void> editPlaylistName(
  BuildContext context,
  MusicController music, {
  LocalPlaylist? playlist,
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _PlaylistNameDialog(playlist: playlist),
  );
  if (name == null || !context.mounted) return;
  await _run(
    context,
    () => playlist == null
        ? music.createLocalPlaylist(name)
        : music.renameLocalPlaylist(playlist.id, name),
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({this.playlist});
  final LocalPlaylist? playlist;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController field = TextEditingController(
    text: widget.playlist?.name ?? '',
  );

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void save() {
    final value = field.text.trim();
    if (value.isNotEmpty) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.playlist == null ? '新建歌单' : '编辑歌单'),
    content: TextField(
      controller: field,
      autofocus: true,
      maxLength: 50,
      decoration: const InputDecoration(labelText: '歌单名称'),
      onSubmitted: (_) => save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: save, child: const Text('保存')),
    ],
  );
}

Future<void> choosePlaylistForSong(
  BuildContext context,
  MusicController music,
  Song song,
) async {
  final id = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          SheetHeader(
            title: '添加到歌单',
            trailing: TextButton.icon(
              icon: const Icon(Icons.add_rounded),
              label: const Text('新建歌单'),
              onPressed: () async {
                final name = await showDialog<String>(
                  context: sheetContext,
                  builder: (_) => const _PlaylistNameDialog(),
                );
                if (name == null || !sheetContext.mounted) return;
                final saved = await _run(
                  sheetContext,
                  () => music.createLocalPlaylist(name, initialSong: song),
                );
                if (!saved || !sheetContext.mounted) return;
                Navigator.pop(sheetContext);
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已新建歌单并添加歌曲')));
                }
              },
            ),
          ),
          ...music.localPlaylists.map(
            (playlist) => ListTile(
              leading: Icon(
                playlist.isFavorites
                    ? Icons.favorite_rounded
                    : Icons.queue_music_rounded,
              ),
              title: Text(playlist.name),
              subtitle: Text(
                playlist.songs.any((item) => sameSong(item, song))
                    ? '已添加'
                    : '${playlist.songs.length} 首歌曲',
              ),
              onTap: () => Navigator.pop(sheetContext, playlist.id),
            ),
          ),
        ],
      ),
    ),
  );
  if (id == null || !context.mounted) return;
  final saved = await _run(context, () => music.addSongToPlaylist(id, song));
  if (saved && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已添加到歌单')));
  }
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

  Future<void> showActions(BuildContext context, LocalPlaylist playlist) async {
    final index = music.localPlaylists.indexWhere(
      (item) => item.id == playlist.id,
    );
    if (index < 0) return;
    final isFirst = index == 0;
    final isLast = index == music.localPlaylists.length - 1;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final card = context.findRenderObject() as RenderBox;
    final anchor = card.localToGlobal(
      Offset(card.size.width, card.size.height),
      ancestor: overlay,
    );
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
                        onLongPress: () => showActions(cardContext, playlist),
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
                            subtitle: Text('${playlist.songs.length} 首歌曲'),
                            trailing: playlist.isFavorites
                                ? const Icon(Icons.chevron_right_rounded)
                                : IconButton(
                                    tooltip: '歌单操作',
                                    icon: const Icon(Icons.more_vert_rounded),
                                    onPressed: () =>
                                        showActions(cardContext, playlist),
                                  ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => LocalPlaylistDetail(
                                  music: music,
                                  id: playlist.id,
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

class LocalPlaylistDetail extends StatelessWidget {
  const LocalPlaylistDetail({
    super.key,
    required this.music,
    required this.id,
    this.wideLayout = false,
  });
  final MusicController music;
  final String id;
  final bool wideLayout;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: music,
    builder: (context, _) {
      final playlist = music.localPlaylists
          .where((item) => item.id == id)
          .firstOrNull;
      final songs = playlist?.songs ?? <Song>[];
      return MusicPageScaffold(
        music: music,
        wideLayout: wideLayout,
        body: SafeArea(
          top: false,
          child: WidePageContent(
            wideLayout: wideLayout,
            child: CustomScrollView(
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
                                : () => music.play(
                                    songs.first,
                                    songs: songs,
                                    localPlaylistId: id,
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
                      else if (wideLayout)
                        SongListLayout(
                          children: songs
                              .map(
                                (song) => QueueSongTile(
                                  music: music,
                                  song: song,
                                  localPlaylistId: id,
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
                                ),
                              )
                              .toList(),
                        )
                      else
                        ...songs.map(
                          (song) => QueueSongTile(
                            music: music,
                            song: song,
                            localPlaylistId: id,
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
    },
  );
}
