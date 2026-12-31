import 'dart:convert';

import 'package:rengar_music/core/music_models.dart';

enum PlaylistMove { first, up, down, last }

/// Represents a playlist in the user's library (cloud favorites/custom/collected or device-local audio).
class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.remoteId,
    this.kind,
    this.songs = const [],
    this.originKey,
    this.remotePlaylist,
    this.removedSongKeys = const [],
  });

  static const localId = 'local_audio';
  static const local = LocalPlaylist(
    id: localId,
    name: '本地歌曲',
    kind: 'local',
  );
  bool get isLocal => id == localId;

  static const favoritesId = 'favorites';
  static const favorites = LocalPlaylist(
    id: favoritesId,
    name: '我喜欢的音乐',
    kind: 'favorites',
  );

  final String id;
  final int? remoteId;
  final String? kind;
  final String name;
  final List<Song> songs;
  final String? originKey;
  final PlaylistEntry? remotePlaylist;
  final List<String> removedSongKeys;

  bool get isFavorites => id == favoritesId || kind == 'favorites';
  bool get isCollected => kind == 'collected';
  bool get isCloud => !isLocal;

  LocalPlaylist copyWith({
    int? remoteId,
    String? kind,
    String? name,
    List<Song>? songs,
    List<String>? removedSongKeys,
    PlaylistEntry? remotePlaylist,
  }) => LocalPlaylist(
    id: id,
    remoteId: remoteId ?? this.remoteId,
    kind: kind ?? this.kind,
    name: name ?? this.name,
    songs: List.unmodifiable(songs ?? this.songs),
    originKey: originKey,
    remotePlaylist: remotePlaylist ?? this.remotePlaylist,
    removedSongKeys: List.unmodifiable(removedSongKeys ?? this.removedSongKeys),
  );

  static Map<String, dynamic> songToJson(Song song) => {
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
    if (song.dataQualities.isNotEmpty) 'officialQualities': song.dataQualities,
  };

  static Song songFromJson(Map<String, dynamic> data) => Song(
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
    dataQualities: List<String>.from(
      data['officialQualities'] as List? ??
          data['dataQualities'] as List? ??
          const [],
    ),
    qualities: List<String>.from(data['qualities'] as List? ?? const []),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (remoteId != null) 'remoteId': remoteId,
    if (kind != null) 'kind': kind,
    'name': name,
    if (originKey != null) 'originKey': originKey,
    if (remotePlaylist != null) 'remotePlaylist': remotePlaylist!.toJson(),
    if (removedSongKeys.isNotEmpty) 'removedSongKeys': removedSongKeys,
    'songs': songs.map(songToJson).toList(),
  };

  factory LocalPlaylist.fromJson(Map<String, dynamic> json) => LocalPlaylist(
    id: json['id'] as String,
    remoteId: json['remoteId'] is num ? (json['remoteId'] as num).toInt() : null,
    kind: json['kind'] as String?,
    name: json['name'] as String,
    originKey: json['originKey'] as String?,
    remotePlaylist: json['remotePlaylist'] is Map
        ? PlaylistEntry.fromPlugin(
            Map<String, dynamic>.from(json['remotePlaylist'] as Map),
            (json['remotePlaylist'] as Map)['sourceId'] as String? ?? '',
          )
        : null,
    removedSongKeys: List<String>.unmodifiable(
      (json['removedSongKeys'] as List? ?? []).cast<String>(),
    ),
    songs: List.unmodifiable(
      (json['songs'] as List).map(
        (item) => songFromJson(Map<String, dynamic>.from(item as Map)),
      ),
    ),
  );
}

String encodeLocalAudioSongs(List<Song> songs) => jsonEncode({
  'version': 1,
  'songs': songs
      .where((song) => song.isLocalAudio)
      .map(LocalPlaylist.songToJson)
      .toList(),
});

List<Song> decodeLocalAudioSongs(String value) {
  final data = jsonDecode(value) as Map<String, dynamic>;
  if (data['version'] != 1 || data['songs'] is! List) {
    throw const FormatException('不支持的本地歌曲数据版本');
  }
  return List.unmodifiable(
    (data['songs'] as List)
        .map(
          (item) =>
              LocalPlaylist.songFromJson(Map<String, dynamic>.from(item as Map)),
        )
        .where((song) => song.isLocalAudio),
  );
}

bool sameSong(Song a, Song b) =>
    a.id == b.id && a.source == b.source && a.sourceId == b.sourceId;

/// Canonical cross-device song identity used by cloud playlists, favorites, and history.
bool sameTrackIdentity(Song a, Song b) =>
    a.id == b.id && a.source == b.source;
