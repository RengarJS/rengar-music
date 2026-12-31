import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/local_playlists.dart' as playlist_views;
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/sheet_header.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

Future<bool> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on PortalAuthRequiredException {
    if (context.mounted) {
      await showPortalLoginDialog(context);
    }
    return false;
  } on ApiException catch (e) {
    if (context.mounted) {
      AppErrors.report(e, fallback: e.message);
    }
    return false;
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
  Widget build(BuildContext context) => GlassAlertDialog(
    title: Text(widget.playlist == null ? '新建歌单' : '编辑歌单'),
    content: TextField(
      controller: field,
      autofocus: true,
      maxLength: 50,
      decoration: const InputDecoration(labelText: '歌单名称'),
      onSubmitted: (_) => save(),
    ),
    actions: [
      GlassButton.ghost(
        onPressed: () => Navigator.pop(context),
        label: const Text('取消'),
      ),
      GlassButton.primary(onPressed: save, label: const Text('保存')),
    ],
  );
}

Future<void> editPlaylistName(
  BuildContext context,
  MusicController music, {
  LocalPlaylist? playlist,
}) async {
  if (!Portal.isLoggedIn) {
    final ok = await showPortalLoginDialog(context);
    if (!ok || !context.mounted) return;
  }
  final name = await showPlaylistNameDialog(context, playlist: playlist);
  if (name == null || !context.mounted) return;
  await _run(
    context,
    () => playlist == null
        ? music.createLocalPlaylist(name)
        : music.renameLocalPlaylist(playlist.id, name),
  );
}

void _showPlaylistMessage(
  BuildContext context,
  MusicController music,
  String playlistId, {
  required Song focusSong,
  required String message,
}) {
  final navigator = Navigator.of(context);
  void viewPlaylist() {
    if (!navigator.mounted) return;
    navigator.push(
      desktopNavbarRoute(
        builder: (_) => Consumer(
          builder: (context, ref, _) {
            final device = ref.watch(deviceInfoProvider);
            return playlist_views.LocalPlaylistDetail(
              music: music,
              id: playlistId,
              wideLayout: device.isPad || device.isPc,
              focusSong: focusSong,
            );
          },
        ),
      ),
    );
  }

  final notifications = GlobalNotifications.maybeOf(context);
  if (notifications != null) {
    notifications.showMessage(
      message,
      bottom: true,
      actionLabel: '查看',
      onAction: viewPlaylist,
    );
  } else {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(label: '查看', onPressed: viewPlaylist),
      ),
    );
  }
}

Future<void> choosePlaylistForSong(
  BuildContext context,
  MusicController music,
  Song song,
) async {
  if (!Portal.isLoggedIn) {
    final ok = await showPortalLoginDialog(context);
    if (!ok || !context.mounted) return;
    await music.syncCloudData();
    if (!context.mounted) return;
  }
  final id = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    useSafeArea: true,
    builder: (sheetContext) => SheetBody(
      child: Column(
        children: [
          SheetHeader(
            title: '添加到歌单',
            trailing: GlassButton.secondary(
              compact: true,
              icon: const Icon(SolarIconsOutline.addCircle, size: 17),
              label: const Text('新建歌单'),
              onPressed: () async {
                final name = await showPlaylistNameDialog(sheetContext);
                if (name == null || !sheetContext.mounted) return;
                String? createdPlaylistId;
                final saved = await _run(sheetContext, () async {
                  createdPlaylistId = await music.createLocalPlaylistAndGetId(
                    name,
                    initialSong: song,
                  );
                });
                if (!saved || !sheetContext.mounted) return;
                Navigator.pop(sheetContext);
                if (context.mounted && createdPlaylistId != null) {
                  _showPlaylistMessage(
                    context,
                    music,
                    createdPlaylistId!,
                    focusSong: song,
                    message: '已新建歌单并添加歌曲',
                  );
                }
              },
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                final playlists = music.localPlaylists
                    .where(
                      (playlist) =>
                          !playlist.isLocal && playlist.remotePlaylist == null,
                    )
                    .toList();
                if (playlists.isEmpty) {
                  return const Center(
                    child: SingleChildScrollView(
                      child: EmptyStateView(
                        icon: SolarIconsOutline.playlistMinimalistic2,
                        title: '暂无可选歌单',
                        subtitle: '点击右上角「新建歌单」创建一个歌单',
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: playlists.length,
                  separatorBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.only(left: 66, right: 16),
                    child: Divider(height: 0.5, thickness: 0.5),
                  ),
                  itemBuilder: (context, index) {
                    final playlist = playlists[index];
                    return AppListRow(
                      leading: SettingsIconBadge(
                        icon: playlist.isFavorites
                            ? SolarIconsBold.heart
                            : SolarIconsOutline.playlistMinimalistic2,
                        color: playlist.isFavorites
                            ? const Color(0xffd96b7b)
                            : null,
                        size: 38,
                        iconSize: 19,
                        radius: 11,
                      ),
                      title: Text(playlist.name),
                      subtitle: Text(
                        playlist.songs.any(
                              (item) => sameTrackIdentity(item, song),
                            )
                            ? '已添加'
                            : '${playlist.songs.length} 首歌曲',
                      ),
                      onTap: () => Navigator.pop(sheetContext, playlist.id),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
  if (id == null || !context.mounted) return;
  final saved = await _run(context, () => music.addSongToPlaylist(id, song));
  if (saved && context.mounted) {
    final playlistName = music.localPlaylists
        .where((playlist) => playlist.id == id)
        .firstOrNull
        ?.name;
    _showPlaylistMessage(
      context,
      music,
      id,
      focusSong: song,
      message: playlistName == null ? '已添加到歌单' : '已添加到「$playlistName」',
    );
  }
}
