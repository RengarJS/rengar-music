import 'api_client.dart';
import 'local_playlists.dart';
import 'music_models.dart';
import 'portal.dart';

class PortalLibrarySummary {
  const PortalLibrarySummary({
    required this.playlists,
    required this.recentPlays,
    required this.playCounts,
    required this.searchHistory,
  });

  final List<LocalPlaylist> playlists;
  final List<Song> recentPlays;
  final List<SongPlayCount> playCounts;
  final List<String> searchHistory;
}

/// Typed client for the portal cloud database APIs (new remote standard).
class PortalMusicApi {
  PortalMusicApi({ApiClient Function()? client})
    : _client = client ?? (() => Portal.api);

  final ApiClient Function() _client;

  ApiClient get _api => _client();

  static Map<String, Object?> trackToJson(Song song) => {
    'id': song.id,
    'provider': song.source,
    'title': song.title,
    'artist': song.artist,
    'album': song.album,
    if (song.cover != null && song.cover!.isNotEmpty) 'cover': song.cover,
    if (song.url != null && song.url!.isNotEmpty) 'url': song.url,
    if (song.duration != null) 'durationMs': song.duration!.inMilliseconds,
    if (song.sourcePluginId != null && song.sourcePluginId!.isNotEmpty)
      'sourcePluginId': song.sourcePluginId,
    if (song.sourceId != null && song.sourceId!.isNotEmpty)
      'sourceId': song.sourceId,
    if (song.identifiers.isNotEmpty) 'identifiers': song.identifiers,
    if (song.qualities.isNotEmpty) 'qualities': song.qualities,
    if (song.dataQualities.isNotEmpty) 'dataQualities': song.dataQualities,
  };

  static Song trackFromJson(Map<String, dynamic> json) {
    final provider = json['provider'] as String? ?? '';
    final sourceId = json['sourceId'] as String?;
    final sourcePluginId = json['sourcePluginId'] as String?;
    final isLocal =
        provider == 'local' &&
        (sourceId == null || sourceId.isEmpty) &&
        (sourcePluginId == null || sourcePluginId.isEmpty);
    return Song(
      id: json['id'] as String,
      title: json['title'] as String,
      artist: json['artist'] as String? ?? '',
      source: provider,
      album: json['album'] as String? ?? '',
      cover: _nonEmpty(json['cover'] as String?),
      url: _nonEmpty(json['url'] as String?),
      duration: json['durationMs'] is num
          ? Duration(milliseconds: (json['durationMs'] as num).toInt())
          : null,
      sourceId: isLocal ? null : _nonEmpty(sourceId),
      sourcePluginId: isLocal ? null : _nonEmpty(sourcePluginId),
      identifiers: Song.parseIdentifiers(json['identifiers']),
      qualities: _stringList(json['qualities']),
      dataQualities: _stringList(json['dataQualities']),
    );
  }

  static LocalPlaylist playlistFromJson(Map<String, dynamic> json) {
    final remoteId = (json['id'] as num).toInt();
    final kind = json['kind'] as String? ?? 'custom';
    final isFavorites = kind == 'favorites';
    final name = isFavorites ? '我喜欢的音乐' : (json['name'] as String? ?? '未命名歌单');
    final rawRemote = json['remotePlaylist'];
    PlaylistEntry? remotePlaylist;
    if (rawRemote is Map) {
      final map = Map<String, dynamic>.from(rawRemote);
      remotePlaylist = PlaylistEntry.fromPlugin(
        map,
        map['sourceId'] as String? ?? '',
        sourcePluginId: _nonEmpty(map['sourcePluginId'] as String?),
      );
    }
    final rawTracks = json['tracks'];
    final songs = rawTracks is List
        ? rawTracks
              .whereType<Map>()
              .map((item) => trackFromJson(Map<String, dynamic>.from(item)))
              .toList()
        : const <Song>[];
    return LocalPlaylist(
      id: isFavorites ? LocalPlaylist.favoritesId : remoteId.toString(),
      remoteId: remoteId,
      kind: kind,
      name: name,
      originKey: _nonEmpty(json['originKey'] as String?),
      remotePlaylist: remotePlaylist,
      songs: List.unmodifiable(songs),
    );
  }

  static SongPlayCount playCountFromJson(Map<String, dynamic> json) {
    final songMap = Map<String, dynamic>.from(json['song'] as Map);
    final count = (json['count'] as num).toInt();
    return SongPlayCount(song: trackFromJson(songMap), count: count);
  }

  Future<PortalLibrarySummary> fetchSummary() async {
    final data = await _api.post('portal/library/summary', const {});
    final playlists = (data['playlists'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => playlistFromJson(Map<String, dynamic>.from(item)))
        .toList();
    final recentPlays = (data['recentPlays'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => trackFromJson(Map<String, dynamic>.from(item)))
        .toList();
    final playCounts = (data['playCounts'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => playCountFromJson(Map<String, dynamic>.from(item)))
        .toList();
    final searchHistory = _stringList(data['searchHistory']);
    return PortalLibrarySummary(
      playlists: playlists,
      recentPlays: recentPlays,
      playCounts: playCounts,
      searchHistory: searchHistory,
    );
  }

  Future<List<LocalPlaylist>> listPlaylists() async {
    final data = await _api.post('portal/playlists/list', const {});
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => playlistFromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<LocalPlaylist> createPlaylist(
    String name, {
    Song? initialTrack,
  }) async {
    final data = await _api.post('portal/playlists/create', {
      'name': name,
      if (initialTrack != null) 'initialTrack': trackToJson(initialTrack),
    });
    return playlistFromJson(data);
  }

  Future<LocalPlaylist> collectPlaylist(
    PlaylistEntry playlist, {
    String? sourcePluginId,
    int? trackCount,
  }) async {
    final effectivePluginId = sourcePluginId ?? playlist.sourcePluginId;
    final effectiveCount = trackCount ?? playlist.trackCount;
    final data = await _api.post('portal/playlists/collect', {
      'playlist': {
        'id': playlist.id,
        'provider': playlist.provider,
        'sourceId': playlist.sourceId,
        if (effectivePluginId != null && effectivePluginId.isNotEmpty)
          'sourcePluginId': effectivePluginId,
        'title': playlist.title.trim().isEmpty
            ? '未命名歌单'
            : playlist.title.trim(),
        'subtitle': playlist.subtitle,
        if (playlist.artwork != null && playlist.artwork!.isNotEmpty)
          'cover': playlist.artwork,
        'trackCount': ?effectiveCount,
      },
    });
    return playlistFromJson(data);
  }

  Future<LocalPlaylist> updatePlaylist(
    int id, {
    String? name,
    int? trackCount,
  }) async {
    final data = await _api.post('portal/playlists/update', {
      'id': id,
      'name': ?name,
      'trackCount': ?trackCount,
    });
    return playlistFromJson(data);
  }

  Future<void> deletePlaylist(int id) async {
    await _api.postBool('portal/playlists/delete', {'id': id});
  }

  Future<void> reorderPlaylists(List<int> ids) async {
    await _api.postBool('portal/playlists/reorder', {'ids': ids});
  }

  Future<({int playlistId, bool added, int trackCount})> addTrack({
    int? playlistId,
    bool favorites = false,
    required Song track,
  }) async {
    final data = await _api.post('portal/playlists/tracks/add', {
      if (favorites) 'target': 'favorites',
      if (!favorites && playlistId != null) 'playlistId': playlistId,
      'track': trackToJson(track),
    });
    return (
      playlistId: (data['playlistId'] as num).toInt(),
      added: data['added'] == true,
      trackCount: (data['trackCount'] as num?)?.toInt() ?? 0,
    );
  }

  Future<({int playlistId, bool removed, int trackCount})> removeTrack({
    int? playlistId,
    bool favorites = false,
    required Song track,
  }) async {
    final data = await _api.post('portal/playlists/tracks/remove', {
      if (favorites) 'target': 'favorites',
      if (!favorites && playlistId != null) 'playlistId': playlistId,
      'provider': track.source,
      'trackId': track.id,
    });
    return (
      playlistId: (data['playlistId'] as num).toInt(),
      removed: data['removed'] == true,
      trackCount: (data['trackCount'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> recordPlay(
    Song track, {
    bool recordRecent = true,
    bool incrementCount = true,
  }) async {
    await _api.post('portal/history/play', {
      'track': trackToJson(track),
      'recordRecent': recordRecent,
      'incrementCount': incrementCount,
    });
  }

  Future<List<Song>> listRecentPlays({int limit = 100}) async {
    final data = await _api.post('portal/history/recent', {'limit': limit});
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => trackFromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> clearRecentPlays() async {
    await _api.postBool('portal/history/recent/clear', const {});
  }

  Future<List<SongPlayCount>> listPlayRanking({int limit = 200}) async {
    final data = await _api.post('portal/history/ranking', {'limit': limit});
    return (data['items'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => playCountFromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<List<String>> listSearchHistory() async {
    final data = await _api.post('portal/search-history/list', const {});
    return _stringList(data['items']);
  }

  Future<List<String>> addSearchHistory(String keyword) async {
    final data = await _api.post('portal/search-history/add', {
      'keyword': keyword,
    });
    return _stringList(data['items']);
  }

  Future<List<String>> removeSearchHistory(String keyword) async {
    final data = await _api.post('portal/search-history/remove', {
      'keyword': keyword,
    });
    return _stringList(data['items']);
  }

  Future<void> clearSearchHistory() async {
    await _api.postBool('portal/search-history/clear', const {});
  }

  static String? _nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;

  static List<String> _stringList(Object? value) => value is List
      ? List<String>.unmodifiable(value.whereType<String>())
      : const [];
}
