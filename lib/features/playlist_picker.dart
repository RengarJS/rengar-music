import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/sheet_header.dart';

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

Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  LocalPlaylist? playlist,
}) => showDialog<String>(
  context: context,
  builder: (_) => _PlaylistNameDialog(playlist: playlist),
);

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

Future<void> editPlaylistName(
  BuildContext context,
  MusicController music, {
  LocalPlaylist? playlist,
}) async {
  final name = await showPlaylistNameDialog(context, playlist: playlist);
  if (name == null || !context.mounted) return;
  await _run(
    context,
    () => playlist == null
        ? music.createLocalPlaylist(name)
        : music.renameLocalPlaylist(playlist.id, name),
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
                final name = await showPlaylistNameDialog(sheetContext);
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
