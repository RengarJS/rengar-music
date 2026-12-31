import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/local_audio.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/features/context_menu.dart';
import 'package:rengar_music/core/local_playlists.dart';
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
      builder: (ctx) => GlassAlertDialog(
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
    if (playlist.isLocal) return;
    final cloud = music.cloudPlaylists;
    final index = cloud.indexWhere((item) => item.id == playlist.id);
    if (index < 0) return;
    final isFirst = index == 0;
    final isLast = index == cloud.length - 1;
    final action = await showContextMenu<_PlaylistAction>(
      context: context,
      globalPosition: globalPosition,
      items: [
        PopupMenuItem(
          value: _PlaylistAction.first,
          enabled: !isFirst,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(SolarIconsOutline.doubleAltArrowUp, size: 20),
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
              Icon(SolarIconsOutline.arrowUp, size: 20),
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
              Icon(SolarIconsOutline.arrowDown, size: 20),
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
              Icon(SolarIconsOutline.doubleAltArrowDown, size: 20),
              SizedBox(width: 16),
              Text('移到最后'),
            ],
          ),
        ),
        if (!playlist.isFavorites && !playlist.isLocal) ...[
          const PopupMenuItem(
            value: _PlaylistAction.edit,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(SolarIconsOutline.pen2, size: 20),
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
                Icon(SolarIconsOutline.trashBinMinimalistic, size: 20),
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
          if (Portal.isLoggedIn)
            IconButton(
              tooltip: '刷新云端歌单',
              onPressed: music.cloudLoading
                  ? null
                  : () => music.syncCloudData(force: true),
              icon: const Icon(SolarIconsOutline.refresh, size: 20),
            ),
          FilledButton.tonalIcon(
            onPressed: () => editPlaylistName(context, music),
            icon: const Icon(SolarIconsOutline.addCircle, size: 19),
            label: const Text('新建歌单'),
          ),
        ],
      ),
      if (!Portal.isLoggedIn) ...[
        const SizedBox(height: 12),
        const PortalLoginPrompt(
          compact: true,
          icon: SolarIconsOutline.cloud,
          title: '登录后同步我的歌单',
          subtitle: '「我喜欢的音乐」、自建歌单与收藏歌单保存在云端',
        ),
      ] else if (music.cloudLoading) ...[
        const SizedBox(height: 8),
        const LinearProgressIndicator(),
      ] else if (music.cloudError != null) ...[
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const CircleAvatar(
              child: Icon(SolarIconsOutline.dangerCircle, size: 21),
            ),
            title: const Text('云端歌单同步失败'),
            subtitle: Text(music.cloudError!),
            trailing: TextButton(
              onPressed: () => music.syncCloudData(force: true),
              child: const Text('重试'),
            ),
          ),
        ),
      ],
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = wideLayout
              ? math.max(1, ((constraints.maxWidth + 12) / 320).floor())
              : 1;
          final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 4,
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
                                playlist.isLocal
                                    ? SolarIconsBold.folder
                                    : playlist.isFavorites
                                    ? SolarIconsBold.heart
                                    : SolarIconsOutline.playlistMinimalistic2,
                                size: 21,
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
                            trailing: const Icon(
                              SolarIconsOutline.altArrowRight,
                              size: 20,
                            ),
                            onTap: () => Navigator.of(context).push(
                              desktopNavbarRoute(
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
  final _scrollController = AutoScrollController(suggestedRowHeight: 80);
  bool _focusScheduled = false;
  bool _importing = false;

  Future<void> _import(bool folder) async {
    final music = widget.music;
    setState(() => _importing = true);
    try {
      final result = await pickLocalAudio(folder);
      if (result.songs.isEmpty && result.failed == 0) return;
      final count = await music.addLocalAudio(result.songs);
      if (!mounted) return;
      final duplicates = result.songs.length - count;
      final message = [
        '已导入 $count 首',
        if (duplicates > 0) '重复 $duplicates 首',
        if (result.failed > 0) '读取失败 ${result.failed} 项，请检查权限和剩余空间',
      ].join('，');
      GlobalNotifications.maybeOf(context)?.showMessage(message, bottom: true);
    } catch (_) {
      if (mounted) AppErrors.report(Exception('导入失败，请检查文件权限和剩余空间'));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleFocus(List<Song> songs) {
    final focusSong = widget.focusSong;
    if (_focusScheduled || focusSong == null) return;
    final focusIndex = songs.indexWhere(
      (song) => sameTrackIdentity(song, focusSong),
    );
    if (focusIndex < 0) return;
    _focusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final currentPlaylist = widget.music.localPlaylists
          .where((playlist) => playlist.id == widget.id)
          .firstOrNull;
      final currentSongs = currentPlaylist?.songs ?? <Song>[];
      final currentIndex = currentSongs.indexWhere(
        (song) => sameTrackIdentity(song, focusSong),
      );
      if (currentIndex >= 0) {
        _scrollController.scrollToIndex(
          currentIndex,
          preferPosition: AutoScrollPosition.middle,
        );
      }
    });
  }

  Widget _songTile(Song song, int index) => AutoScrollTag(
    key: ValueKey('playlist_${widget.id}_song_$index'),
    controller: _scrollController,
    index: index,
    child: QueueSongTile(
      music: widget.music,
      song: song,
      localPlaylistId: widget.id,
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
                GlassSliverAppBar(title: playlist?.name ?? '歌单'),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                  sliver: SliverList.list(
                    children: [
                      if (playlist?.isLocal == true) ...[
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _importing
                                  ? null
                                  : () => _import(false),
                              icon: const Icon(
                                SolarIconsOutline.musicNote2,
                                size: 19,
                              ),
                              label: const Text('选择歌曲'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _importing
                                  ? null
                                  : () => _import(true),
                              icon: const Icon(
                                SolarIconsOutline.folderOpen,
                                size: 19,
                              ),
                              label: const Text('选择文件夹'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text('歌曲会复制到应用内，占用本机空间。导入文件夹时包含子文件夹。'),
                        if (_importing) const LinearProgressIndicator(),
                        const SizedBox(height: 16),
                      ],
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
                          GlassPlayAllButton(
                            onPressed: songs.isEmpty
                                ? null
                                : () => widget.music.play(
                                    songs.first,
                                    songs: songs,
                                    localPlaylistId: widget.id,
                                  ),
                          ),
                        ],
                      ),
                      if (songs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              playlist?.isLocal == true
                                  ? '请选择歌曲或文件夹导入本地音乐'
                                  : '还没有歌曲，去搜索并添加喜欢的音乐吧。',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else if (widget.wideLayout)
                        SongListLayout(
                          children: List.generate(
                            songs.length,
                            (index) => _songTile(songs[index], index),
                          ),
                        )
                      else
                        ...List.generate(
                          songs.length,
                          (index) => _songTile(songs[index], index),
                        ),
                    ],
                  ),
                ),
                const PlayerScrollEnd(),
              ],
            ),
          ),
        ),
      );
    },
  );
}
