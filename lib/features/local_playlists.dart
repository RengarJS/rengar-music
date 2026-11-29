import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';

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
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('添加到歌单', style: TextStyle(fontWeight: FontWeight.w800)),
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
              onTap: () => Navigator.pop(context, playlist.id),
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

class LocalPlaylists extends StatelessWidget {
  const LocalPlaylists({super.key, required this.music});
  final MusicController music;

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
      ...music.localPlaylists.map(
        (playlist) => Card(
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
                : PopupMenuButton<String>(
                    tooltip: '歌单操作',
                    onSelected: (value) {
                      if (value == 'edit') {
                        editPlaylistName(context, music, playlist: playlist);
                      }
                      if (value == 'delete') delete(context, playlist);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('编辑')),
                      PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    LocalPlaylistDetail(music: music, id: playlist.id),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class LocalPlaylistDetail extends StatelessWidget {
  const LocalPlaylistDetail({super.key, required this.music, required this.id});
  final MusicController music;
  final String id;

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
        appBar: AppBar(title: Text(playlist?.name ?? '歌单')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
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
                        : () => music.play(songs.first, songs: songs),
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
              else
                ...songs.map(
                  (song) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        song.artist,
                        song.album,
                      ].where((value) => value.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: '从歌单移除',
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      onPressed: () => _run(
                        context,
                        () => music.removeSongFromPlaylist(id, song),
                      ),
                    ),
                    onTap: () => music.play(song, songs: songs),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
