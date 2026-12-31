import 'package:rengar_music/core/plugin_manifest.dart';

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.source,
    this.album = '',
    this.cover,
    this.playbackInfo,
    this.url,
    this.duration,
    this.identifiers = const {},
    this.qualities = const [],
    this.dataQualities = const [],
    this.sourceId,
    this.sourcePluginId,
  });
  final String id, title, artist, source, album;
  final String? cover, url;
  final ({String title, String artist})? playbackInfo;
  String get playbackTitle => playbackInfo?.title ?? title;
  String get playbackArtist => playbackInfo?.artist ?? artist;
  final Duration? duration;
  final Map<String, String> identifiers;
  final List<String> qualities, dataQualities;

  static Map<String, String> parseIdentifiers(Object? value) {
    if (value == null) return const {};
    if (value is! Map<String, dynamic> ||
        value.entries.any(
          (e) =>
              e.key.trim().isEmpty ||
              e.key == '__proto__' ||
              e.value is! String ||
              (e.value as String).trim().isEmpty,
        )) {
      throw const FormatException('歌曲资源标识无效');
    }
    return Map<String, String>.unmodifiable(value);
  }

  final String? sourceId;
  // Stable plugin identity makes it possible to rebind an imported library.
  final String? sourcePluginId;

  bool get isLocalAudio => source == 'local' && sourceId == null;

  Song withPlaybackSource(String id) => Song(
    id: this.id,
    title: title,
    artist: artist,
    source: source,
    album: album,
    cover: cover,
    duration: duration,
    identifiers: identifiers,
    dataQualities: dataQualities,
    sourceId: id,
  );

  Song withSourcePluginId(String? pluginId) => Song(
    id: id,
    title: title,
    artist: artist,
    source: source,
    album: album,
    cover: cover,
    url: url,
    duration: duration,
    identifiers: identifiers,
    qualities: qualities,
    dataQualities: dataQualities,
    sourceId: sourceId,
    sourcePluginId: pluginId,
  );

  Song withCover(String? localCover, {Song? match}) => Song(
    playbackInfo: match == null
        ? playbackInfo
        : (
            title: match.title.trim(),
            artist: match.artist.trim().isEmpty ? artist : match.artist.trim(),
          ),
    id: id,
    title: title,
    artist: artist,
    source: source,
    album: album,
    cover: localCover,
    url: url,
    duration: duration,
    identifiers: identifiers,
    qualities: qualities,
    dataQualities: dataQualities,
    sourceId: sourceId,
    sourcePluginId: sourcePluginId,
  );

  factory Song.fromPlugin(
    Map<String, dynamic> json, {
    required String sourceId,
    bool fromData = false,
  }) => Song(
    id: json['id'] as String,
    title: json['title'] as String,
    artist:
        (json['artists'] as List?)?.join('、') ??
        json['subtitle'] as String? ??
        '',
    source: json['provider'] as String,
    identifiers: parseIdentifiers(json['identifiers']),
    sourceId: sourceId,
    album: json['album'] as String? ?? '',
    cover: json['cover'] as String?,
    duration: json['durationMs'] == null
        ? null
        : Duration(milliseconds: json['durationMs'] as int),
    qualities: fromData
        ? const []
        : List<String>.from(json['qualities'] as List? ?? const []),
    dataQualities: fromData
        ? List<String>.from(json['qualities'] as List? ?? const [])
        : const [],
  );
}

class MusicSource {
  const MusicSource({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.pluginId,
    this.isAdapter = false,
    this.adapterId,
    this.providers = const [],
    this.qualities = const [],
    this.platforms = const [],
    this.aggregate,
  });
  final String id, name, version, author;
  final String pluginId;
  final bool isAdapter;
  bool get isData =>
      !isAdapter && platforms.isNotEmpty && !platforms.any((p) => p.canResolve);
  final String? adapterId;
  final List<String> providers;
  final List<String> qualities;
  final List<PluginProvider> platforms;
  final PluginProvider? aggregate;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'author': author,
    'pluginId': pluginId,
    if (isAdapter) 'isAdapter': true,
    if (adapterId != null) 'adapterId': adapterId,
    'providers': providers,
    'qualities': qualities,
    if (aggregate != null)
      'aggregate': {
        'capabilities': aggregate!.capabilities,
        'searchTypes': aggregate!.searchTypes.map((t) => t.toJson()).toList(),
      },
    'platforms': platforms
        .map(
          (p) => {
            'id': p.id,
            'name': p.name,
            'capabilities': p.capabilities,
            'searchTypes': p.searchTypes.map((t) => t.toJson()).toList(),
            'qualities': p.qualities,
            'qualityNames': p.qualityNames,
            if (p.qualitySourceIds.isNotEmpty)
              'qualitySourceIds': p.qualitySourceIds,
          },
        )
        .toList(),
  };
  factory MusicSource.fromJson(Map<String, dynamic> json) {
    final platforms = (json['platforms'] as List? ?? [])
        .whereType<Map>()
        .where((p) => p['id'] is String && p['name'] is String)
        .map(
          (p) => PluginProvider(
            id: p['id'] as String,
            name: p['name'] as String,
            searchTypes: SearchType.parse(p['searchTypes']),
            capabilities:
                (p['capabilities'] is List
                        ? p['capabilities'] as List
                        : const [])
                    .whereType<String>()
                    .toList(),
            qualitySourceIds: Map<String, String>.from(
              p['qualitySourceIds'] as Map? ?? const {},
            ),
            qualityNames:
                (p['qualityNames'] is Map ? p['qualityNames'] as Map : const {})
                    .map(
                      (key, value) =>
                          MapEntry(key.toString(), value.toString()),
                    ),
            qualities:
                (p['qualities'] is List ? p['qualities'] as List : const [])
                    .whereType<String>()
                    .toList(),
          ),
        )
        .toList();
    return MusicSource(
      id: json['id'] as String,
      name: json['name'] as String,
      version: json['version'] as String,
      author: json['author'] as String,
      pluginId: json['pluginId'] as String,
      isAdapter: json['isAdapter'] == true,
      adapterId: json['adapterId'] as String?,
      providers: (json['providers'] as List? ?? [])
          .whereType<String>()
          .toList(),
      qualities: (json['qualities'] as List? ?? [])
          .whereType<String>()
          .toList(),
      platforms: platforms,
      aggregate: PluginProvider.parseAggregate(json['aggregate'], platforms),
    );
  }
}

class PlaylistEntry {
  PlaylistEntry.fromPlugin(
    Map<String, dynamic> json,
    this.sourceId, {
    String? sourcePluginId,
  }) : id = json['id'] as String,
       provider = json['provider'] as String,
       title = json['title'] as String,
       subtitle = json['subtitle'] as String? ?? '',
       artwork = json['cover'] as String?,
       trackCount = json['trackCount'] as int?,
       sourcePluginId = sourcePluginId ?? json['sourcePluginId'] as String?;

  final String id, provider, sourceId, title, subtitle;
  final String? artwork;
  final int? trackCount;
  final String? sourcePluginId;

  String get originKey => '$provider:$id';

  PlaylistEntry withTrackCount(int count) => PlaylistEntry.fromPlugin(
    {...toJson(), 'trackCount': count},
    sourceId,
    sourcePluginId: sourcePluginId,
  );

  PlaylistEntry withSource({String? sourceId, String? sourcePluginId}) =>
      PlaylistEntry.fromPlugin(
        toJson(),
        sourceId ?? this.sourceId,
        sourcePluginId: sourcePluginId ?? this.sourcePluginId,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider,
    'title': title,
    'subtitle': subtitle,
    'cover': artwork,
    'trackCount': ?trackCount,
    'sourceId': sourceId,
    'sourcePluginId': ?sourcePluginId,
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

class SearchSection {
  SearchSection(this.category, this.sourceId, this.providerId);
  final SearchType category;
  final String sourceId;
  final String? providerId;
  final pages = <List<Map<String, dynamic>>>[];
  final cursors = <String>{};
  String? nextCursor;
  bool loading = false, failed = false;
}

class SearchGroupSelection {
  const SearchGroupSelection({
    required this.name,
    required this.cover,
    required this.songs,
    required this.artist,
    required this.preview,
    required this.index,
    required this.offset,
    required this.section,
  });

  final String name;
  final String? cover;
  final List<Song> songs;
  final bool artist;
  final bool preview;
  final int index;
  final double offset;
  final SearchSection section;
}
