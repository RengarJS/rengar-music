import 'dart:async';

import 'package:flutter/services.dart';

import 'downloads.dart';
import 'local_playlists.dart';
import 'music.dart';

class CarPlayLibrary {
  CarPlayLibrary(this.music);

  final MusicController music;
  static const channel = MethodChannel('rengar_music/carplay');
  final _actions = <int, Future<bool> Function()>{};
  int _token = 0;
  int _request = 0;
  PlaylistEntry? _remote;
  final _tracks = <Song>[];
  String? _cursor;

  Future<void> connect() async {
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'browse':
          final [String key, int offset, int limit] = call.arguments as List;
          return browse(key, offset, limit);
        case 'play':
          return play(call.arguments as int);
        default:
          throw MissingPluginException();
      }
    });
    await channel.invokeMethod<void>('ready');
  }

  Future<bool> play(int token) async {
    final action = _actions[token];
    return action != null && await action();
  }

  Future<List<Map<String, Object>>> browse(
    String key,
    int offset,
    int limit,
  ) async {
    if (limit < 1 || offset < 0) throw ArgumentError('无效分页');
    final request = ++_request;
    _actions.clear();
    final rows = <Map<String, Object>>[];
    final lists = music.localPlaylists;
    final library = lists.where((p) => !p.isFavorites && !p.isLocal).toList();
    final selected = lists.where((p) => 'list:${p.id}' == key).firstOrNull;
    final remote = selected?.remotePlaylist;
    if (_remote != remote || offset == 0) {
      _remote = remote;
      _tracks.clear();
      _cursor = null;
    }
    if (remote != null) {
      while (_tracks.length < offset + limit &&
          (_tracks.isEmpty || _cursor != null)) {
        final (songs, next) = await music
            .playlistSongs(remote, cursor: _cursor)
            .timeout(const Duration(seconds: 15));
        if (request != _request) return [];
        _tracks.addAll(songs);
        _cursor = next == _cursor || songs.isEmpty ? null : next;
        if (_cursor == null) break;
      }
    }
    final downloads = key == 'downloads'
        ? music.downloads.tasks
              .where((t) => t.status == DownloadStatus.completed)
              .toList()
        : <DownloadTask>[];
    final songs = switch (key) {
      'queue' => music.queue,
      'recent' => music.recentPlays,
      'downloads' => downloads.map((t) => t.song).toList(),
      'lists' => <Song>[],
      _ => remote != null ? List.of(_tracks) : selected?.songs ?? <Song>[],
    };
    final length = key == 'lists' ? library.length : songs.length;
    if (offset > 0) rows.add({'title': '上一页', 'offset': offset - limit});
    final cursor = _cursor;
    for (var i = offset; i < length && i < offset + limit; i++) {
      if (key == 'lists') {
        rows.add({'title': library[i].name, 'list': 'list:${library[i].id}'});
        continue;
      }
      final song = songs[i];
      final token = ++_token;
      _actions[token] = () async {
        if (key == 'queue') {
          final index = music.queue.indexWhere((s) => sameSong(s, song));
          if (index < 0) return false;
          await music.playQueueIndex(index);
        } else if (key == 'downloads') {
          if (!await music.playDownload(downloads[i])) return false;
        } else {
          await music.play(
            song,
            songs: songs,
            playlist: remote,
            cursor: cursor,
            localPlaylistId: remote == null ? selected?.id : null,
          );
        }
        final current = music.current;
        return current != null &&
            sameSong(current, song) &&
            music.playbackError == null;
      };
      rows.add({
        'title': song.playbackTitle,
        'artist': song.playbackArtist,
        'playing': music.current != null && sameSong(music.current!, song),
        'token': token,
      });
    }
    if (offset + limit < length || cursor != null) {
      rows.add({'title': '下一页', 'offset': offset + limit});
    }
    return rows;
  }
}
