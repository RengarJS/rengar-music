import 'dart:convert';

import 'package:rengar_music/core/music.dart';

enum PlaylistMove { first, up, down, last }

/// Versioned, portable representation of the user's locally managed library.
class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.songs = const [],
    this.originKey,
    this.remotePlaylist,
    this.removedSongKeys = const [],
  });

  static const localId = 'local_audio';
  static const local = LocalPlaylist(id: localId, name: '本地歌曲');
  bool get isLocal => id == localId;

  static const favoritesId = 'favorites';
  static const favorites = LocalPlaylist(id: favoritesId, name: '我喜欢的音乐');

  final String id;
  final String name;
  final List<Song> songs;
  final String? originKey;
  final PlaylistEntry? remotePlaylist;
  final List<String> removedSongKeys;
  bool get isFavorites => id == favoritesId;

  LocalPlaylist copyWith({
    String? name,
    List<Song>? songs,
    List<String>? removedSongKeys,
    PlaylistEntry? remotePlaylist,
  }) => LocalPlaylist(
    id: id,
    name: name ?? this.name,
    songs: List.unmodifiable(songs ?? this.songs),
    originKey: originKey,
    remotePlaylist: remotePlaylist ?? this.remotePlaylist,
    removedSongKeys: List.unmodifiable(removedSongKeys ?? this.removedSongKeys),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (originKey != null) 'originKey': originKey,
    if (remotePlaylist != null) 'remotePlaylist': remotePlaylist!.toJson(),
    if (removedSongKeys.isNotEmpty) 'removedSongKeys': removedSongKeys,
    'songs': songs
        .map(
          (song) => {
            'id': song.id,
            'title': song.title,
            'artist': song.artist,
            'source': song.source,
            'sourceId': song.sourceId,
            'sourcePluginId': song.sourcePluginId,
            'album': song.album,
            'cover': song.cover,
            'url': song.url,
            'durationMs': song.duration?.inMilliseconds,
            if (song.identifiers.isNotEmpty) 'identifiers': song.identifiers,
            'qualities': song.qualities,
            if (song.officialQualities.isNotEmpty)
              'officialQualities': song.officialQualities,
          },
        )
        .toList(),
  };

  factory LocalPlaylist.fromJson(Map<String, dynamic> json) => LocalPlaylist(
    id: json['id'] as String,
    name: json['name'] as String,
    originKey: json['originKey'] as String?,
    remotePlaylist: json['remotePlaylist'] is Map
        ? PlaylistEntry.fromPlugin(
            Map<String, dynamic>.from(json['remotePlaylist'] as Map),
            (json['remotePlaylist'] as Map)['sourceId'] as String,
          )
        : null,
    removedSongKeys: List<String>.unmodifiable(
      (json['removedSongKeys'] as List? ?? []).cast<String>(),
    ),
    songs: List.unmodifiable(
      (json['songs'] as List).map((item) {
        final data = Map<String, dynamic>.from(item as Map);
        return Song(
          id: data['id'] as String,
          title: data['title'] as String,
          artist: data['artist'] as String,
          source: data['source'] as String,
          sourceId: data['sourceId'] as String?,
          sourcePluginId: data['sourcePluginId'] as String?,
          album: data['album'] as String? ?? '',
          cover: data['cover'] as String?,
          url: data['url'] as String?,
          duration: data['durationMs'] is num
              ? Duration(milliseconds: (data['durationMs'] as num).toInt())
              : null,
          identifiers: Song.parseIdentifiers(data['identifiers']),
          officialQualities: List<String>.from(
            data['officialQualities'] as List? ?? const [],
          ),
          qualities: List<String>.from(data['qualities'] as List? ?? const []),
        );
      }),
    ),
  );
}

String encodeLocalLibrary(List<LocalPlaylist> playlists) => jsonEncode({
  'version': 1,
  'playlists': playlists.map((playlist) => playlist.toJson()).toList(),
});

List<LocalPlaylist> decodeLocalLibrary(String value) {
  final data = jsonDecode(value) as Map<String, dynamic>;
  if (data['version'] != 1) throw const FormatException('不支持的歌单数据版本');
  final playlists = (data['playlists'] as List)
      .map(
        (item) =>
            LocalPlaylist.fromJson(Map<String, dynamic>.from(item as Map)),
      )
      .toList();
  var foundFavorites = false;
  final result = <LocalPlaylist>[];
  for (final playlist in playlists) {
    if (playlist.isLocal) {
      if (!result.any((item) => item.isLocal)) {
        result.add(
          LocalPlaylist.local.copyWith(
            songs: playlist.songs.where((song) => song.isLocalAudio).toList(),
          ),
        );
      }
    } else if (!playlist.isFavorites) {
      result.add(playlist);
    } else if (!foundFavorites) {
      foundFavorites = true;
      result.add(playlist.copyWith(name: '我喜欢的音乐'));
    }
  }
  if (!foundFavorites) result.insert(0, LocalPlaylist.favorites);
  if (!result.any((item) => item.isLocal)) {
    result.insert(1, LocalPlaylist.local);
  }
  return result;
}

bool sameSong(Song a, Song b) =>
    a.id == b.id && a.source == b.source && a.sourceId == b.sourceId;
