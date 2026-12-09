import 'package:rengar_music/core/ceru_manifest.dart';

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.source,
    this.album = '',
    this.cover,
    this.url,
    this.duration,
    this.raw = const {},
    this.sourceId,
    this.sourcePluginId,
  });
  final String id, title, artist, source, album;
  final String? cover, url;
  final Duration? duration;
  final Map<String, dynamic> raw;
  final String? sourceId;
  // Stable plugin identity makes it possible to rebind an imported library.
  final String? sourcePluginId;

  Song withSourcePluginId(String? pluginId) => Song(
    id: id,
    title: title,
    artist: artist,
    source: source,
    album: album,
    cover: cover,
    url: url,
    duration: duration,
    raw: raw,
    sourceId: sourceId,
    sourcePluginId: pluginId,
  );

  Song withCover(String? localCover) => Song(
    id: id,
    title: title,
    artist: artist,
    source: source,
    album: album,
    cover: localCover,
    url: url,
    duration: duration,
    raw: raw,
    sourceId: sourceId,
    sourcePluginId: sourcePluginId,
  );

  factory Song.fromJson(Map<String, dynamic> json) => Song(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    artist: '${json['artist'] ?? ''}',
    source: '${json['source'] ?? ''}',
    album: '${json['album'] ?? ''}',
    cover: json['cover'] as String?,
    url: json['url'] as String?,
    raw: Map<String, dynamic>.unmodifiable(json),
  );

  factory Song.fromCeru(Map<String, dynamic> json, {String? sourceId}) {
    final ref = json['ref'] is Map
        ? Map<String, dynamic>.from(json['ref'] as Map)
        : <String, dynamic>{};
    final metadata = json['metadata'] is Map
        ? Map<String, dynamic>.from(json['metadata'] as Map)
        : <String, dynamic>{};
    final album = metadata['album'] is Map
        ? Map<String, dynamic>.from(metadata['album'] as Map)
        : <String, dynamic>{};
    final artists = metadata['artists'] is List
        ? (metadata['artists'] as List).whereType<String>().join('、')
        : '';
    return Song(
      id: '${ref['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      artist: artists.isEmpty ? '${json['subtitle'] ?? ''}' : artists,
      source: '${ref['providerId'] ?? ''}',
      album: '${album['title'] ?? ''}',
      cover: metadata['artworkUrl'] as String?,
      duration: (metadata['durationMs'] ?? json['durationMs']) is num
          ? Duration(
              milliseconds:
                  ((metadata['durationMs'] ?? json['durationMs']) as num)
                      .toInt(),
            )
          : null,
      raw: json,
      sourceId: sourceId,
    );
  }
}

class MusicSource {
  const MusicSource({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    this.pluginId = '',
    this.providers = const [],
    this.qualities = const [],
    this.platforms = const [],
  });
  final String id, name, version, author;
  final String pluginId;
  final List<String> providers;
  final List<String> qualities;
  final List<CeruProvider> platforms;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'author': author,
    'pluginId': pluginId,
    'providers': providers,
    'qualities': qualities,
    'platforms': platforms
        .map(
          (p) => {
            'id': p.id,
            'name': p.name,
            'protocols': p.protocols,
            'qualities': p.qualities,
          },
        )
        .toList(),
  };
  factory MusicSource.fromJson(Map<String, dynamic> json) => MusicSource(
    id: json['id'] as String,
    name: json['name'] as String,
    version: json['version'] as String,
    author: json['author'] as String,
    pluginId: json['pluginId'] as String? ?? '',
    providers: (json['providers'] as List? ?? []).whereType<String>().toList(),
    qualities: (json['qualities'] as List? ?? []).whereType<String>().toList(),
    platforms: (json['platforms'] as List? ?? [])
        .whereType<Map>()
        .where((p) => p['id'] is String && p['name'] is String)
        .map(
          (p) => CeruProvider(
            id: p['id'] as String,
            name: p['name'] as String,
            protocols:
                (p['protocols'] is List ? p['protocols'] as List : const [])
                    .whereType<String>()
                    .toList(),
            qualities:
                (p['qualities'] is List ? p['qualities'] as List : const [])
                    .whereType<String>()
                    .toList(),
          ),
        )
        .toList(),
  );
}

class PlaylistEntry {
  PlaylistEntry.fromCeru(Map<String, dynamic> json, this.sourceId)
    : ref = json['ref'] is Map
          ? Map<String, dynamic>.from(json['ref'] as Map)
          : {},
      title = '${json['title'] ?? ''}',
      subtitle = '${json['subtitle'] ?? ''}',
      artwork = json['playlist'] is Map
          ? (json['playlist'] as Map)['artworkUrl'] as String?
          : null,
      trackCount = _playlistTrackCount(json);
  final Map<String, dynamic> ref;
  final String sourceId, title, subtitle;
  final String? artwork;
  final int? trackCount;

  static int? _playlistTrackCount(Map<String, dynamic> json) {
    final playlist = json['playlist'];
    final count = playlist is Map ? playlist['trackCount'] : null;
    return count is int && count >= 0 ? count : null;
  }

  PlaylistEntry withTrackCount(int count) => PlaylistEntry.fromCeru({
    ...toJson(),
    'playlist': {'artworkUrl': artwork, 'trackCount': count},
  }, sourceId);

  Map<String, dynamic> toJson() => {
    'ref': ref,
    'title': title,
    'subtitle': subtitle,
    'playlist': {
      'artworkUrl': artwork,
      if (trackCount != null) 'trackCount': trackCount,
    },
    'sourceId': sourceId,
  };
}

enum PlaybackMode { sequential, repeatAll, repeatOne, shuffle, repeatCount }

class SongPlayCount {
  const SongPlayCount({required this.song, required this.count});
  final Song song;
  final int count;
}

enum SourceUpdateResult { updated, upToDate, cancelled }

enum SourceImportResult { imported, replaced, sameVersion, cancelled }
