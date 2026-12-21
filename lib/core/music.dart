import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/diagnostic_log.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/ios_playback_task.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/plugin_stream.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:rengar_music/core/source_download.dart';

import 'package:amlv/amlv.dart' show LyricLine;

export 'package:rengar_music/core/music_models.dart';

ProgressiveAudioSource _preciseDarwinSource(
  Uri uri, {
  Map<String, String>? headers,
  Object? tag,
}) => ProgressiveAudioSource(
  uri,
  headers: headers,
  tag: tag,
  options: const ProgressiveAudioSourceOptions(
    darwinAssetOptions: DarwinAssetOptions(
      preferPreciseDurationAndTiming: true,
    ),
  ),
);

// Returns null when either version cannot be ordered reliably.
int? compareSourceVersions(String left, String right) {
  final pattern = RegExp(
    r'^[vV]?(\d+(?:\.\d+)*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z.-]+)?$',
  );
  final a = pattern.firstMatch(left.trim());
  final b = pattern.firstMatch(right.trim());
  if (a == null || b == null) return null;
  final aParts = a[1]!.split('.');
  final bParts = b[1]!.split('.');
  final count = max(aParts.length, bParts.length);
  for (var i = 0; i < count; i++) {
    final av = i < aParts.length ? BigInt.parse(aParts[i]) : BigInt.zero;
    final bv = i < bParts.length ? BigInt.parse(bParts[i]) : BigInt.zero;
    final comparison = av.compareTo(bv);
    if (comparison != 0) return comparison;
  }
  final aPre = a[2];
  final bPre = b[2];
  if (aPre == null || bPre == null) {
    if (aPre == bPre) return 0;
    return aPre == null ? 1 : -1;
  }
  final aIds = aPre.split('.');
  final bIds = bPre.split('.');
  for (var i = 0; i < min(aIds.length, bIds.length); i++) {
    final an = BigInt.tryParse(aIds[i]);
    final bn = BigInt.tryParse(bIds[i]);
    final comparison = an != null && bn != null
        ? an.compareTo(bn)
        : an != null
        ? -1
        : bn != null
        ? 1
        : aIds[i].compareTo(bIds[i]);
    if (comparison != 0) return comparison;
  }
  return aIds.length.compareTo(bIds.length);
}

class _RecommendationCacheEntry {
  const _RecommendationCacheEntry(this.value, this.expiresAt);

  final Object value;
  final DateTime expiresAt;
}

class MusicController extends ChangeNotifier {
  MusicController({
    AudioPlayer? player,
    CeruRuntime? runtime,
    MusicStorage? storage,
    AudioCache? audioCache,
    DownloadManager? downloadManager,
    AudioPlayer Function()? recoveryPlayerFactory,
    this.sourceLoadTimeout = const Duration(seconds: 20),
    this.sourceStopTimeout = const Duration(seconds: 2),
  }) : audioCache = audioCache ?? AudioCache(),
       _player = player ?? _createPlayer(),
       _recoveryPlayerFactory =
           recoveryPlayerFactory ?? (player == null ? _createPlayer : null),
       runtime = runtime ?? CeruRuntime(),
       storage = storage ?? MusicStorage() {
    downloads =
        downloadManager ??
        DownloadManager(
          storage: this.storage,
          resolve: _resolveDownload,
          resolveLyrics: _resolveDownloadLyrics,
        );
    downloads.addListener(_downloadsChanged);
  }
  AudioPlayer _player;
  static AudioPlayer _createPlayer() => Platform.isAndroid
      ? MixingAudioPlayer()
      : AudioPlayer(useProxyForRequestHeaders: Platform.isWindows);
  AudioPlayer get player => _player;
  final AudioPlayer Function()? _recoveryPlayerFactory;
  final AudioCache audioCache;
  final Duration sourceLoadTimeout;
  final Duration sourceStopTimeout;
  final CeruRuntime runtime;
  final MusicStorage storage;
  static const _recommendationCacheDuration = Duration(minutes: 5);
  final Map<String, _RecommendationCacheEntry> _recommendationCache = {};
  final Map<String, Future<Object>> _recommendationRequests = {};
  int _recommendationCacheGeneration = 0;
  late final DownloadManager downloads;

  void _downloadsChanged() {
    if (!_disposed) notifyListeners();
  }

  Future<DownloadAddress> _resolveDownload(Song song, String? quality) async {
    if (song.url != null) return DownloadAddress(song.url!);
    final source = sources
        .where((item) => item.id == song.sourceId)
        .firstOrNull;
    final ref = song.raw['ref'];
    if (source == null || ref is! Map || song.source.isEmpty) {
      throw const FormatException('找不到歌曲所属的音源');
    }
    final dir = await getApplicationSupportDirectory();
    final script = await File('${dir.path}/sources/${source.id}.js')
        .readAsString();
    final manifest = CeruManifest.parse(script);
    if (!manifest.providers.any((p) => p.id == song.source && p.canResolve)) {
      throw const FormatException('该平台不支持下载');
    }
    final result = await runtime.resolve(
      script: script,
      providerId: song.source,
      resource: Map<String, dynamic>.from(ref),
      quality: quality,
    );
    if (result['ok'] != true || result['url'] is! String) {
      throw const FormatException('获取下载地址失败');
    }
    final headers = <String, String>{};
    final rawHeaders = result['requestHeaders'];
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        if (entry.key is! String ||
            entry.value is! String ||
            !RegExp(r"^[!#\$%&'*+.^_`|~0-9A-Za-z-]+$")
                .hasMatch(entry.key as String) ||
            (entry.value as String).contains(RegExp(r'[\r\n]'))) {
          throw const FormatException('音源返回了无效的请求头');
        }
        headers[entry.key as String] = entry.value as String;
      }
    }
    return DownloadAddress(result['url'] as String, headers);
  }

  Future<Map<String, dynamic>?> _resolveDownloadLyrics(Song song) async {
    final source = sources
        .where((item) => item.id == song.sourceId)
        .firstOrNull;
    final ref = song.raw['ref'];
    if (source == null || ref is! Map || song.source.isEmpty) return null;
    final dir = await getApplicationSupportDirectory();
    final script = await File('${dir.path}/sources/${source.id}.js')
        .readAsString();
    final manifest = CeruManifest.parse(script);
    if (!manifest.providers.any((p) => p.id == song.source && p.canGetLyrics)) {
      return null;
    }
    return runtime.lyrics(
      script: script,
      providerId: song.source,
      resource: Map<String, dynamic>.from(ref),
    );
  }

  bool _storageInitialized = false;
  List<MusicSource> sources = [];
  static const selectedSourcePreferenceKey = 'selected_source_id';
  String? _selectedSourceId;
  int _providerLoadGeneration = 0;
  Map<String, Map<String, String>> _platformQualities = {};
  Map<String, String> _selectedProviders = {};

  String? qualityForPlatform(MusicSource source, CeruProvider provider) {
    if (!provider.canResolve || provider.qualities.isEmpty) return null;
    final selected = _platformQualities[source.id]?[provider.id];
    if (provider.qualities.contains(selected)) return selected;
    return provider.qualities[provider.qualities.length > 1 ? 1 : 0];
  }

  Future<void> selectPlatformQuality(
    MusicSource source,
    CeruProvider provider,
    String quality,
  ) async {
    final existing = sources.where((item) => item.id == source.id).firstOrNull;
    final actual = existing?.platforms
        .where((item) => item.id == provider.id && item.canResolve)
        .firstOrNull;
    if (actual == null || !actual.qualities.contains(quality)) return;
    (_platformQualities[source.id] ??= {})[provider.id] = quality;
    notifyListeners();
    if (_storageInitialized) {
      await storage.savePlatformQualities(_platformQualities);
    }
  }

  static List<String> _manifestQualities(CeruManifest manifest) => manifest
      .providers
      .where((provider) => provider.canResolve)
      .expand((provider) => provider.qualities)
      .toSet()
      .toList();

  MusicSource? get selectedSource =>
      sources
          .where(
            (source) =>
                source.pluginId.isNotEmpty && source.id == _selectedSourceId,
          )
          .firstOrNull ??
      sources.where((source) => source.pluginId.isNotEmpty).firstOrNull;
  List<LocalPlaylist> _localPlaylists = [LocalPlaylist.favorites];
  List<LocalPlaylist> get localPlaylists => List.unmodifiable(_localPlaylists);
  Future<void>? _libraryLoading;
  bool _libraryReadable = true;
  List<String> _searchHistory = [];
  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  Future<void>? _historyLoading;
  List<Song> _recentPlays = [];
  List<Song> get recentPlays => List.unmodifiable(_recentPlays);
  Future<void>? _recentPlaysLoading;
  bool _recentPlaysReadable = true;

  List<SongPlayCount> _playCounts = [];
  Future<void>? _playCountsLoading;
  bool _playCountsReadable = true;

  List<SongPlayCount> get playRanking {
    final ranking = _playCounts.asMap().entries.toList();
    // The underlying list is ordered by most recent play, including ties.
    ranking.sort((a, b) {
      final count = b.value.count.compareTo(a.value.count);
      return count != 0 ? count : a.key.compareTo(b.key);
    });
    return List.unmodifiable(ranking.map((entry) => entry.value));
  }

  Future<void> loadPlayCounts() => _playCountsLoading ??= () async {
    try {
      final data = await storage.readPlayCounts();
      if (data != null) {
        if (data['version'] != 1 || data['entries'] is! List) {
          throw const FormatException();
        }
        final entries = <SongPlayCount>[];
        for (final item in data['entries'] as List) {
          final entry = Map<String, dynamic>.from(item as Map);
          final count = entry['count'];
          if (count is! int || count < 1) throw const FormatException();
          final song = LocalPlaylist.fromJson({
            'id': 'ranking',
            'name': '',
            'songs': [entry['song']],
          }).songs.single;
          if (entries.any((existing) => sameSong(existing.song, song))) {
            throw const FormatException();
          }
          entries.add(SongPlayCount(song: song, count: count));
        }
        _playCounts = entries;
      }
    } catch (_) {
      _playCountsReadable = false;
    }
    if (!_disposed) notifyListeners();
  }();

  /// Refreshes the portable data after a backup has been restored.
  Future<void> reloadBackupData() async {
    _localPlaylists = [LocalPlaylist.favorites];
    _libraryLoading = null;
    _libraryReadable = true;
    _recentPlays = [];
    _recentPlaysLoading = null;
    _recentPlaysReadable = true;
    _playCounts = [];
    _playCountsLoading = null;
    _playCountsReadable = true;
    _searchHistory = [];
    _historyLoading = null;
    await Future.wait([
      _loadLocalLibrary(),
      loadRecentPlays(),
      loadPlayCounts(),
      loadSearchHistory(),
    ]);
    if (!_disposed) notifyListeners();
  }

  Future<void> _recordPlayCount(Song song) async {
    await loadPlayCounts();
    if (_disposed) return;
    final index = _playCounts.indexWhere((entry) => sameSong(entry.song, song));
    final count = index < 0 ? 1 : _playCounts.removeAt(index).count + 1;
    _playCounts.insert(
      0,
      SongPlayCount(song: _songForLocalLibrary(song), count: count),
    );
    notifyListeners();
    if (!_playCountsReadable) return;
    final songs =
        LocalPlaylist(
              id: 'ranking',
              name: '',
              songs: _playCounts.map((entry) => entry.song).toList(),
            ).toJson()['songs']
            as List;
    await storage.savePlayCounts({
      'version': 1,
      'entries': [
        for (var i = 0; i < _playCounts.length; i++)
          {'song': songs[i], 'count': _playCounts[i].count},
      ],
    });
  }

  Future<void> loadRecentPlays() => _recentPlaysLoading ??= () async {
    try {
      final data = await storage.readRecentPlays();
      if (data != null) {
        if (data['version'] != 1) throw const FormatException();
        _recentPlays = _uniqueSongs(
          LocalPlaylist.fromJson({
            'id': 'recent',
            'name': '',
            'songs': data['songs'],
          }).songs,
        ).take(100).toList();
      }
    } catch (_) {
      _recentPlaysReadable = false;
    }
    if (!_disposed) notifyListeners();
  }();

  Future<void> _recordRecentPlay(Song song) async {
    await loadRecentPlays();
    if (_disposed) return;
    _recentPlays.removeWhere((item) => sameSong(item, song));
    _recentPlays.insert(0, _songForLocalLibrary(song));
    if (_recentPlays.length > 100) _recentPlays = _recentPlays.sublist(0, 100);
    notifyListeners();
    if (!_recentPlaysReadable) return;
    final snapshot = {
      'version': 1,
      'songs': LocalPlaylist(
        id: 'recent',
        name: '',
        songs: _recentPlays,
      ).toJson()['songs'],
    };
    await storage.saveRecentPlays(snapshot);
  }

  Future<void> loadSearchHistory() => _historyLoading ??= () async {
    _searchHistory = await storage.readSearchHistory();
    if (!_disposed) notifyListeners();
  }();

  Future<void> _saveSearchHistory() {
    return storage.saveSearchHistory(_searchHistory);
  }

  Future<void> addSearchHistory(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) return;
    await loadSearchHistory();
    _searchHistory.remove(query);
    _searchHistory.insert(0, query);
    if (_searchHistory.length > 20) {
      _searchHistory = _searchHistory.sublist(0, 20);
    }
    if (!_disposed) notifyListeners();
    await _saveSearchHistory();
  }

  Future<void> removeSearchHistory(String keyword) async {
    await loadSearchHistory();
    _searchHistory.remove(keyword);
    if (!_disposed) notifyListeners();
    await _saveSearchHistory();
  }

  Future<void> clearSearchHistory() async {
    await loadSearchHistory();
    _searchHistory.clear();
    if (!_disposed) notifyListeners();
    await _saveSearchHistory();
  }

  Future<void> _loadLocalLibrary() => _libraryLoading ??= () async {
    final stored = await storage.readLibrary();
    if (stored != null) {
      try {
        _localPlaylists = decodeLocalLibrary(stored);
      } catch (_) {
        // Never overwrite a library we cannot read, including future versions.
        _libraryReadable = false;
      }
    }
    if (!_disposed) notifyListeners();
  }();

  Future<void> _ensureLocalLibraryWritable() async {
    await _loadLocalLibrary();
    if (!_libraryReadable) throw const FormatException('无法读取歌单数据');
  }

  Future<void> _saveLocalLibrary() {
    return storage.saveLibrary(encodeLocalLibrary(_localPlaylists));
  }

  Future<void> createLocalPlaylist(String name, {Song? initialSong}) async {
    await createLocalPlaylistAndGetId(name, initialSong: initialSong);
  }

  Future<String> createLocalPlaylistAndGetId(
    String name, {
    Song? initialSong,
  }) async {
    await _ensureLocalLibraryWritable();
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const FormatException('请输入歌单名称');
    var id = DateTime.now().microsecondsSinceEpoch.toString();
    while (_localPlaylists.any((item) => item.id == id)) {
      id += '0';
    }
    _localPlaylists = [
      ..._localPlaylists,
      LocalPlaylist(
        id: id,
        name: trimmed,
        songs: initialSong == null ? [] : [_songForLocalLibrary(initialSong)],
      ),
    ];
    notifyListeners();
    await _saveLocalLibrary();
    return id;
  }

  String _playlistOriginKey(PlaylistEntry playlist) {
    Object? canonicalize(Object? value) {
      if (value is Map) {
        final keys = value.keys.cast<String>().toList()..sort();
        return {for (final key in keys) key: canonicalize(value[key])};
      }
      if (value is List) return value.map(canonicalize).toList();
      return value;
    }

    return jsonEncode([playlist.sourceId, canonicalize(playlist.ref)]);
  }

  LocalPlaylist? collectedPlaylist(PlaylistEntry playlist) => _localPlaylists
      .where((item) => item.originKey == _playlistOriginKey(playlist))
      .firstOrNull;

  final Map<String, Future<String>> _playlistCollections = {};

  /// Saves playlist metadata without fetching or storing the remote songs.
  Future<String> collectPlaylist(PlaylistEntry playlist, {int? trackCount}) {
    final key = _playlistOriginKey(playlist);
    return _playlistCollections.putIfAbsent(key, () async {
      try {
        return await _collectPlaylist(playlist, trackCount: trackCount);
      } finally {
        _playlistCollections.remove(key);
      }
    });
  }

  Future<String> _collectPlaylist(
    PlaylistEntry playlist, {
    int? trackCount,
  }) async {
    await _ensureLocalLibraryWritable();
    final existing = collectedPlaylist(playlist);
    if (existing != null) return existing.id;

    var id = DateTime.now().microsecondsSinceEpoch.toString();
    while (_localPlaylists.any((item) => item.id == id)) {
      id += '0';
    }
    final copy = LocalPlaylist(
      id: id,
      name: playlist.title.trim().isEmpty ? '未命名歌单' : playlist.title.trim(),
      originKey: _playlistOriginKey(playlist),
      remotePlaylist: trackCount == null
          ? playlist
          : playlist.withTrackCount(trackCount),
    );
    _localPlaylists = [..._localPlaylists, copy];
    try {
      await _saveLocalLibrary();
    } catch (_) {
      _localPlaylists = _localPlaylists.where((item) => item.id != id).toList();
      if (!_disposed) notifyListeners();
      rethrow;
    }
    if (!_disposed) notifyListeners();
    return id;
  }

  Future<void> updateCollectedPlaylistTrackCount(
    PlaylistEntry playlist,
    int count,
  ) async {
    await _ensureLocalLibraryWritable();
    final existing = collectedPlaylist(playlist);
    if (existing?.remotePlaylist == null ||
        existing!.remotePlaylist!.trackCount == count) {
      return;
    }
    _localPlaylists = _localPlaylists
        .map(
          (item) => item.id == existing.id
              ? item.copyWith(
                  remotePlaylist: item.remotePlaylist!.withTrackCount(count),
                )
              : item,
        )
        .toList();
    if (!_disposed) notifyListeners();
    await _saveLocalLibrary();
  }

  Future<void> renameLocalPlaylist(String id, String name) async {
    await _ensureLocalLibraryWritable();
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const FormatException('请输入歌单名称');
    if (id == LocalPlaylist.favoritesId) return;
    _localPlaylists = _localPlaylists
        .map((item) => item.id == id ? item.copyWith(name: trimmed) : item)
        .toList();
    notifyListeners();
    await _saveLocalLibrary();
  }

  Future<void> deleteLocalPlaylist(String id) async {
    await _ensureLocalLibraryWritable();
    if (id == LocalPlaylist.favoritesId) return;
    _localPlaylists = _localPlaylists.where((item) => item.id != id).toList();
    notifyListeners();
    await _saveLocalLibrary();
  }

  Future<void> moveLocalPlaylist(String id, PlaylistMove move) async {
    await _ensureLocalLibraryWritable();
    final index = _localPlaylists.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final destination = switch (move) {
      PlaylistMove.first => 0,
      PlaylistMove.up => (index - 1).clamp(0, _localPlaylists.length - 1),
      PlaylistMove.down => (index + 1).clamp(0, _localPlaylists.length - 1),
      PlaylistMove.last => _localPlaylists.length - 1,
    };
    if (destination == index) return;
    final reordered = List<LocalPlaylist>.of(_localPlaylists);
    final playlist = reordered.removeAt(index);
    reordered.insert(destination, playlist);
    _localPlaylists = reordered;
    notifyListeners();
    await _saveLocalLibrary();
  }

  Song _songForLocalLibrary(Song song) {
    final pluginId =
        song.sourcePluginId ??
        sources
            .where((source) => source.id == song.sourceId)
            .firstOrNull
            ?.pluginId;
    return song.withSourcePluginId(pluginId);
  }

  Future<void> addSongToPlaylist(String id, Song song) async {
    await _ensureLocalLibraryWritable();
    if (_localPlaylists.any(
      (item) => item.id == id && item.remotePlaylist != null,
    )) {
      throw const FormatException('收藏的歌单不能编辑歌曲');
    }
    final storedSong = _songForLocalLibrary(song);
    _localPlaylists = _localPlaylists
        .map(
          (item) =>
              item.id == id &&
                  !item.songs.any((existing) => sameSong(existing, song))
              ? item.copyWith(songs: [...item.songs, storedSong])
              : item,
        )
        .toList();
    notifyListeners();
    await _saveLocalLibrary();
  }

  Future<void> removeSongFromPlaylist(String id, Song song) async {
    await _ensureLocalLibraryWritable();
    if (_localPlaylists.any(
      (item) => item.id == id && item.remotePlaylist != null,
    )) {
      throw const FormatException('收藏的歌单不能编辑歌曲');
    }
    _localPlaylists = _localPlaylists
        .map(
          (item) => item.id == id
              ? item.copyWith(
                  songs: item.songs
                      .where((existing) => !sameSong(existing, song))
                      .toList(),
                )
              : item,
        )
        .toList();
    notifyListeners();
    await _saveLocalLibrary();
  }

  bool isFavorite(Song song) => _localPlaylists
      .firstWhere((item) => item.isFavorites)
      .songs
      .any((item) => sameSong(item, song));

  List<Song> results = [];
  final List<List<Song>> searchPages = [];
  String? searchNextCursor;
  int? searchTotalEstimate;

  int? get searchPageEstimate {
    final total = searchTotalEstimate;
    if (total == null || total <= 0) return null;
    if (searchNextCursor == null) return searchPages.length;
    final estimate = (total + 19) ~/ 20;
    return estimate > searchPages.length ? estimate : searchPages.length + 1;
  }

  void _updateSearchTotal(Map<String, dynamic> page) {
    final total = page['totalEstimate'];
    if (total is num && total.isFinite && total >= 0 && total <= 1000000000) {
      searchTotalEstimate = total.toInt();
    }
  }

  final Set<String> _usedSearchCursors = {};
  bool loadingMoreSearch = false;
  String? searchMoreError;
  String? _searchScript;
  String? _searchProviderId;
  String? _searchSourceId;

  void _resetSearchPages() {
    searchPages.clear();
    searchNextCursor = null;
    searchTotalEstimate = null;
    _usedSearchCursors.clear();
    loadingMoreSearch = false;
    searchMoreError = null;
    _searchScript = null;
    _searchProviderId = null;
    _searchSourceId = null;
    playlistSearchPages.clear();
    playlistSearchNextCursor = null;
    playlistSearchTotalEstimate = null;
    _usedPlaylistSearchCursors.clear();
    loadingMorePlaylistSearch = false;
    playlistSearchMoreError = null;
    _playlistSearchScript = null;
    _playlistSearchProviderId = null;
    _playlistSearchSourceId = null;
  }

  List<PlaylistEntry> playlistResults = [];
  final List<List<PlaylistEntry>> playlistSearchPages = [];
  String? playlistSearchNextCursor;
  int? playlistSearchTotalEstimate;
  bool loadingMorePlaylistSearch = false;
  String? playlistSearchMoreError;
  final Set<String> _usedPlaylistSearchCursors = {};
  String? _playlistSearchScript;
  String? _playlistSearchProviderId;
  String? _playlistSearchSourceId;

  int? get playlistSearchPageEstimate {
    final total = playlistSearchTotalEstimate;
    if (total == null || total <= 0) return null;
    if (playlistSearchNextCursor == null) return playlistSearchPages.length;
    final estimate = (total + 19) ~/ 20;
    return estimate > playlistSearchPages.length
        ? estimate
        : playlistSearchPages.length + 1;
  }

  void _updatePlaylistSearchTotal(Map<String, dynamic> page) {
    final total = page['totalEstimate'];
    if (total is num && total.isFinite && total >= 0 && total <= 1000000000) {
      playlistSearchTotalEstimate = total.toInt();
    }
  }

  List<Song> queue = [];
  List<CeruProvider> searchProviders = [];
  List<CeruProvider> recommendationProviders = [];
  String? selectedProvider;
  String? error;
  bool searching = false;
  bool playlistSearching = false;
  bool hasSearched = false;
  String? searchQuery;
  bool _disposed = false;
  Song? current;
  List<LyricLine> lyrics = [];
  int _lyricsOffsetTenths = 0;
  Duration get lyricsOffset =>
      Duration(milliseconds: _lyricsOffsetTenths * 100);
  int get lyricsOffsetTenths => _lyricsOffsetTenths;

  void adjustLyricsOffset(int tenths) {
    _lyricsOffsetTenths += tenths;
    notifyListeners();
  }

  bool lyricsLoading = false;
  String? lyricsError;
  int _lyricsGeneration = 0;
  final Map<String, List<LyricLine>> _lyricsCache = {};
  int _searchGeneration = 0;
  int _playGeneration = 0;
  CeruCancellationToken? _playCancellation;
  int? _loadingSourceGeneration;
  Future<void>? _interruptingSourceLoad;
  int queueIndex = -1;
  int failedQueueIndex = -1;
  Song? resolvingSong;
  String? playbackError;
  Song? _qualitySong;
  List<String> _songQualities = [];
  String? _currentQuality;
  String? _qualityAnchor;
  String? _unavailableQuality;
  final _qualitySwitches =
      StreamController<
        ({String unavailable, String selected, String source})
      >.broadcast();
  Stream<({String unavailable, String selected, String source})>
  get qualitySwitches => _qualitySwitches.stream;
  final Set<String> _attemptedQualities = {};
  final Set<(String, String)> _attemptedPlatforms = {};
  Song? _platformFallbackOriginal;
  bool _qualityStartPlaying = true;
  Duration _loadingPlaybackPosition = Duration.zero;
  bool _handlingPlayerError = false;
  int? _deferredPlayerFailure;
  AudioSource? _loadedCachedSource;

  /// Downloaded songs available to the active playback session.
  ///
  /// When set, their audio is loaded from disk instead of resolving a stream.
  Map<(String, String, String?), DownloadTask> _localDownloads = const {};

  List<String> get currentSongQualities =>
      current != null &&
          _qualitySong != null &&
          sameSong(current!, _qualitySong!)
      ? List.unmodifiable(_songQualities)
      : const [];
  String? get currentSongQuality =>
      currentSongQualities.isEmpty ? null : _currentQuality;

  /// Download options for any song, without changing the current playback.
  ({List<String> qualities, String? preferred}) downloadQualitiesForSong(
    Song song,
  ) {
    final playing = current;
    if (playing != null &&
        sameSong(playing, song) &&
        playing.sourceId == song.sourceId &&
        currentSongQualities.isNotEmpty) {
      return (qualities: currentSongQualities, preferred: currentSongQuality);
    }
    if (song.url != null) return (qualities: const [], preferred: null);
    final source = sources
        .where((item) => item.id == song.sourceId)
        .firstOrNull;
    final provider = source?.platforms
        .where((item) => item.id == song.source && item.canResolve)
        .firstOrNull;
    if (source == null || provider == null) {
      return (qualities: const [], preferred: null);
    }
    final qualities = _qualitiesForSong(song, provider);
    return (
      qualities: qualities,
      preferred: _initialSongQuality(
        qualityForPlatform(source, provider),
        provider,
        qualities,
      ),
    );
  }

  List<String> _qualitiesForSong(Song song, CeruProvider provider) {
    final metadata = song.raw['metadata'];
    final advertised = metadata is Map ? metadata['qualities'] : null;
    final songQualities = advertised is List
        ? advertised
              .whereType<String>()
              .where((quality) => quality.isNotEmpty)
              .toSet()
        : <String>{};
    final declared = provider.qualities.toSet().toList();
    final qualities = declared.isEmpty
        ? songQualities.toList()
        : songQualities.isEmpty
        ? declared
        : declared.where(songQualities.contains).toList();
    return _orderedQualities(qualities);
  }

  int? _qualityRank(String quality) {
    final bitrate = RegExp(
      r'^(\d+)k$',
      caseSensitive: false,
    ).firstMatch(quality);
    if (bitrate != null) return int.tryParse(bitrate[1]!);
    return switch (quality.toLowerCase()) {
      'lossless' => 1000,
      'flac' => 1000,
      'flac24bit' => 2000,
      'hires' => 3000,
      'atmos' => 4000,
      'atmos_plus' => 5000,
      'master' => 6000,
      _ => null,
    };
  }

  /// VBR/lossless sources need AVFoundation's precise timing option so that
  /// the timeline exposed to lyrics and the seek bar matches the audio clock.
  bool _needsPreciseTiming(String? quality) {
    if (quality == null) return false;
    final rank = _qualityRank(quality);
    return rank != null && rank >= 1000;
  }

  List<String> _orderedQualities(List<String> input) {
    final qualities = List<String>.of(input);
    // Unknown labels keep the provider's order rather than guessing their rank.
    if (qualities.every((quality) => _qualityRank(quality) != null)) {
      qualities.sort((a, b) => _qualityRank(a)!.compareTo(_qualityRank(b)!));
    }
    return qualities;
  }

  String? _initialSongQuality(
    String? preferred,
    CeruProvider provider,
    List<String> qualities,
  ) {
    if (qualities.contains(preferred)) return preferred;
    final ordered = _orderedQualities(provider.qualities);
    final index = ordered.indexOf(preferred ?? '');
    if (index >= 0) {
      for (var i = index - 1; i >= 0; i--) {
        if (qualities.contains(ordered[i])) return ordered[i];
      }
      for (var i = index + 1; i < ordered.length; i++) {
        if (qualities.contains(ordered[i])) return ordered[i];
      }
    }
    return qualities.firstOrNull;
  }

  Future<void> _prepareRestoredSongQualities() async {
    final song = current;
    if (song == null || song.url != null || song.sourceId == null) return;
    final source = sources
        .where((item) => item.id == song.sourceId)
        .firstOrNull;
    if (source == null) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final script = await File('${dir.path}/sources/${source.id}.js')
          .readAsString();
      if (_disposed || current == null || !sameSong(current!, song)) return;
      final provider = CeruManifest.parse(script).providers
          .where((item) => item.id == song.source && item.canResolve)
          .firstOrNull;
      if (provider == null) return;
      _qualitySong = song;
      _songQualities = _qualitiesForSong(song, provider);
      _currentQuality = _initialSongQuality(
        qualityForPlatform(source, provider),
        provider,
        _songQualities,
      );
    } catch (_) {
      // Missing or invalid sources remain retryable from the restored queue.
    }
  }

  String? _nextQuality() {
    final anchor = _songQualities.indexOf(_qualityAnchor ?? '');
    if (anchor < 0) return null;
    for (var i = anchor - 1; i >= 0; i--) {
      if (!_attemptedQualities.contains(_songQualities[i])) {
        return _songQualities[i];
      }
    }
    for (var i = anchor + 1; i < _songQualities.length; i++) {
      if (!_attemptedQualities.contains(_songQualities[i])) {
        return _songQualities[i];
      }
    }
    return null;
  }

  void _setSongPlatformQuality(Song song, String quality, {String? onlyIf}) {
    final source = sources
        .where((item) => item.id == song.sourceId)
        .firstOrNull;
    final provider = source?.platforms
        .where((item) => item.id == song.source && item.canResolve)
        .firstOrNull;
    if (source == null ||
        provider == null ||
        (onlyIf != null && qualityForPlatform(source, provider) != onlyIf)) {
      return;
    }
    unawaited(
      selectPlatformQuality(
        source,
        provider,
        quality,
      ).catchError((Object _) {}),
    );
  }

  Future<void> selectSongQuality(String quality) async {
    final song = current;
    if (song == null || !currentSongQualities.contains(quality)) {
      return;
    }
    _setSongPlatformQuality(song, quality);
    if (quality == _currentQuality) {
      _unavailableQuality = null;
      if (resolvingSong != null) {
        // The user has accepted the currently loading quality, including an
        // automatic fallback. Future retries should start from that choice.
        _qualityAnchor = quality;
        _attemptedQualities
          ..clear()
          ..add(quality);
      }
      return;
    }
    final loading = resolvingSong != null;
    final position = loading
        ? _loadingPlaybackPosition
        : _restoredPlayback
        ? _restoredPosition
        : player.position;
    await _playSong(
      song,
      _detachedCurrent ? -1 : queueIndex,
      position: position,
      requestedQuality: quality,
      startPlaying: loading
          ? _qualityStartPlaying
          : !_restoredPlayback && player.playing,
    );
  }

  Future<bool> _retryNextQuality(
    Song song,
    int index, {
    Duration? position,
    required bool startPlaying,
  }) async {
    final next = _nextQuality();
    if (next == null ||
        _qualitySong == null ||
        !sameSong(_qualitySong!, song)) {
      return false;
    }
    _unavailableQuality ??= _currentQuality;
    await _playSong(
      song,
      index,
      position: position,
      requestedQuality: next,
      startPlaying: startPlaying,
      preserveQualityAttempts: true,
    );
    return true;
  }

  Future<bool> _retryNextPlatform(
    Song song,
    int index, {
    Duration? position,
    required bool startPlaying,
  }) async {
    final original = _platformFallbackOriginal;
    if (original == null ||
        original.artist.trim().isEmpty ||
        song.url != null ||
        _localDownloads.containsKey(_songKey(song))) {
      return false;
    }
    final generation = _playGeneration;
    final candidates = <(MusicSource, CeruProvider)>[
      for (final source in sources)
        for (final provider in source.platforms)
          if (provider.canSearch && provider.canResolve) (source, provider),
    ];
    final currentIndex = candidates.indexWhere(
      (item) => item.$1.id == song.sourceId && item.$2.id == song.source,
    );
    if (currentIndex >= 0) {
      candidates.addAll(candidates.sublist(0, currentIndex));
      candidates.removeRange(0, currentIndex + 1);
    }
    String normalize(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    for (final (source, provider) in candidates) {
      if (!_attemptedPlatforms.add((source.id, provider.id))) continue;
      try {
        final dir = await getApplicationSupportDirectory();
        final script = await File('${dir.path}/sources/${source.id}.js')
            .readAsString();
        if (_disposed || generation != _playGeneration) return true;
        final page = await runtime.searchPage(
          script: script,
          providerId: provider.id,
          query: '${original.title} ${original.artist}',
        );
        if (_disposed || generation != _playGeneration) return true;
        final match = _ceruItems(page)
            .map((item) => Song.fromCeru(item, sourceId: source.id))
            .where(
              (candidate) =>
                  candidate.id.isNotEmpty &&
                  candidate.source == provider.id &&
                  normalize(candidate.title) == normalize(original.title) &&
                  normalize(candidate.artist) == normalize(original.artist),
            )
            .firstOrNull;
        if (match == null) continue;
        if (index >= 0 &&
            index < queue.length &&
            sameSong(queue[index], song)) {
          queue[index] = match;
        } else if (index >= 0) {
          return true;
        }
        await _playSong(
          match,
          index,
          position: position,
          startPlaying: startPlaying,
          preservePlatformAttempts: true,
        );
        return true;
      } catch (_) {
        if (_disposed || generation != _playGeneration) return true;
      }
    }
    return false;
  }

  Future<void> _handlePlayerFailure(int generation) async {
    if (_disposed || generation != _playGeneration || resolvingSong != null) {
      return;
    }
    if (_handlingPlayerError) {
      _deferredPlayerFailure = generation;
      return;
    }
    _handlingPlayerError = true;
    try {
      final failedSource = _loadedCachedSource;
      if (failedSource != null) audioCache.discard(failedSource);
      _loadedCachedSource = null;
      final song = current;
      if (song != null &&
          await _retryNextQuality(
            song,
            _detachedCurrent ? -1 : queueIndex,
            position: player.position,
            startPlaying: _qualityStartPlaying,
          )) {
        return;
      }
      if (song != null &&
          await _retryNextPlatform(
            song,
            _detachedCurrent ? -1 : queueIndex,
            position: player.position,
            startPlaying: _qualityStartPlaying,
          )) {
        return;
      }
      if (_disposed || generation != _playGeneration) return;
      final failedPosition = player.position;
      try {
        await _interruptSourceLoad(stop: true);
      } catch (_) {}
      if (_disposed || generation != _playGeneration) return;
      _restoredPlayback = true;
      _restoredPosition = failedPosition;
      failedQueueIndex = queueIndex;
      playbackError = '播放失败，请检查网络或重试';
      notifyListeners();
      unawaited(_saveQueue());
    } finally {
      _handlingPlayerError = false;
      final deferred = _deferredPlayerFailure;
      _deferredPlayerFailure = null;
      if (deferred != null && !_disposed && deferred == _playGeneration) {
        unawaited(_handlePlayerFailure(deferred));
      }
    }
  }

  StreamSubscription<ProcessingState>? _processingSubscription;
  StreamSubscription<PlayerException>? _errorSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  PlaybackMode playbackMode = PlaybackMode.sequential;
  int playbackCount = 2;
  int _completedPlaybackCount = 0;
  PlaylistEntry? _queuePlaylist;
  bool _playlistSession = false;
  String? _localQueuePlaylistId;
  List<Song> _normalQueue = [];
  final Set<(String, String, String?)> _knownPlaylistSongs = {};
  bool _detachedCurrent = false;
  int? _detachedPlayGeneration;

  int get _navigationIndex {
    final pending = resolvingSong;
    if (pending != null) {
      final index = queue.indexWhere((song) => sameSong(song, pending));
      if (index >= 0) return index;
    }
    return queueIndex;
  }

  bool get canSkipTracks =>
      _navigationIndex >= 0 || (_detachedCurrent && queue.isNotEmpty);

  PluginStreamServer? _pluginStreamServer;

  void _cancelPlayRequest() {
    _pluginStreamServer?.close();
    _pluginStreamServer = null;
    _playCancellation?.cancel();
    _playCancellation = null;
  }

  Future<void>? _interruptSourceLoad({bool stop = false}) {
    if (_loadingSourceGeneration == null && !stop) {
      return _interruptingSourceLoad;
    }
    _loadingSourceGeneration = null;
    final pending = _interruptingSourceLoad;
    if (pending != null) return pending;
    late final Future<void> interruption;
    final stoppingPlayer = player;
    interruption = (() async {
      try {
        // A platform player can fail to acknowledge stop after a source error.
        // Do not let that block every subsequent attempt to load a song.
        await Future<void>.sync(stoppingPlayer.stop).timeout(sourceStopTimeout);
      } on TimeoutException {
        _replaceStalledPlayer(stoppingPlayer);
      } catch (_) {
        // Loading the next source can still recover a failed stop.
      } finally {
        if (identical(_interruptingSourceLoad, interruption)) {
          _interruptingSourceLoad = null;
        }
      }
    })();
    return _interruptingSourceLoad = interruption;
  }

  void _replaceStalledPlayer(AudioPlayer stalled) {
    final factory = _recoveryPlayerFactory;
    if (_disposed || factory == null || !identical(player, stalled)) return;
    _player = factory();
    try {
      final volume = stalled.volume;
      final speed = stalled.speed;
      unawaited(player.setVolume(volume).catchError((Object _) {}));
      unawaited(player.setSpeed(speed).catchError((Object _) {}));
    } catch (_) {
      // Playback can still recover if the old player cannot report settings.
    }
    if (_processingSubscription != null) _bindPlayerListeners();
    notifyListeners();
    // Disposing a stalled native player can itself wait for the same lock.
    unawaited(stalled.dispose().catchError((Object _) {}));
  }

  (String, String, String?) _songKey(Song song) =>
      (song.id, song.source, song.sourceId);

  bool _samePlaylist(PlaylistEntry a, PlaylistEntry b) =>
      a.sourceId == b.sourceId &&
      a.ref['id'] == b.ref['id'] &&
      a.ref['providerId'] == b.ref['providerId'] &&
      a.ref['pluginId'] == b.ref['pluginId'] &&
      a.ref['scope'] == b.ref['scope'];

  void notePlaylistSongs(PlaylistEntry playlist, Iterable<Song> songs) {
    if (_playlistSession &&
        _queuePlaylist != null &&
        _samePlaylist(_queuePlaylist!, playlist)) {
      final before = _knownPlaylistSongs.length;
      _knownPlaylistSongs.addAll(songs.map(_songKey));
      if (_knownPlaylistSongs.length != before) unawaited(_saveQueue());
    }
  }

  void _switchToNormalQueue() {
    if (!_playlistSession) return;
    ++_queueGeneration;
    _queuePageRequest = null;
    _waitingForNext = false;
    _pendingRemovedIndex = null;
    queueLoading = false;
    queueLoadError = null;
    _queuePlaylist = null;
    _localQueuePlaylistId = null;
    queueCursor = null;
    _playlistSession = false;
    _knownPlaylistSongs.clear();
    _removedRemoteSongs.clear();
    queue = List.of(_normalQueue);
    queueIndex = -1;
    failedQueueIndex = -1;
    _detachedCurrent = current != null || resolvingSong != null;
    _detachedPlayGeneration = resolvingSong == null ? null : _playGeneration;
    _shuffleHistory.clear();
    _shuffleHistoryIndex = -1;
  }

  String? queueCursor;
  bool queueLoading = false;
  String? queueLoadError;
  int _queueGeneration = 0;
  Future<void>? _queuePageRequest;
  final List<Song> _shuffleHistory = [];
  int _shuffleHistoryIndex = -1;
  final Random _random = Random();
  final List<Song> _removedRemoteSongs = [];
  bool _restoredPlayback = false;
  bool _waitingForNext = false;
  Future<void>? _manualPageSkip;
  int _pendingManualNext = 0;
  int _manualSkipGeneration = 0;
  int _manualSkipPlayGeneration = 0;
  int? _pendingRemovedIndex;
  Duration _restoredPosition = Duration.zero;
  Timer? _positionSaveTimer;
  Timer? _sleepTimer;
  DateTime? sleepTimerEnd;

  Future<void> initialize() async {
    await storage.initialize();
    _storageInitialized = true;
    if (_disposed) return;
    await downloads.load();
    if (_disposed) return;
    await _loadLocalLibrary();
    if (_disposed) return;
    await loadRecentPlays();
    if (_disposed) return;
    await loadPlayCounts();
    if (_disposed) return;
    try {
      sources = (await storage.readSources())
          .map(
            (value) =>
                MusicSource.fromJson(jsonDecode(value) as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      sources = [];
    }
    // Read platform declarations from older source files on upgrade.
    for (var i = 0; i < sources.length; i++) {
      final source = sources[i];
      if (source.platforms.isNotEmpty || source.pluginId.isEmpty) continue;
      try {
        final dir = await getApplicationSupportDirectory();
        final script = await File('${dir.path}/sources/${source.id}.js')
            .readAsString();
        final manifest = CeruManifest.parse(script);
        sources[i] = MusicSource(
          id: source.id,
          name: source.name,
          version: source.version,
          author: source.author,
          pluginId: source.pluginId,
          providers: source.providers,
          qualities: _manifestQualities(manifest),
          platforms: manifest.providers,
        );
      } catch (_) {
        // Keep the source available even if its script cannot be read.
      }
    }
    try {
      final saved = await storage.readPlatformQualities();
      if (saved != null) {
        _platformQualities = {
          for (final entry in saved.entries)
            if (entry.value is Map)
              entry.key: {
                for (final item in (entry.value as Map).entries)
                  if (item.key is String && item.value is String)
                    item.key as String: item.value as String,
              },
        };
      } else {
        final legacy = await storage.readSourceQualities() ?? {};
        for (final source in sources) {
          final selected = legacy[source.id];
          if (selected is! String) continue;
          for (final provider in source.platforms) {
            if (provider.canResolve && provider.qualities.contains(selected)) {
              (_platformQualities[source.id] ??= {})[provider.id] = selected;
            }
          }
        }
        await storage.savePlatformQualities(_platformQualities);
      }
    } catch (_) {
      _platformQualities = {};
    }
    try {
      final saved = await storage.readSelectedProviders() ?? {};
      _selectedProviders = {
        for (final entry in saved.entries)
          if (entry.value is String) entry.key: entry.value as String,
      };
    } catch (_) {
      _selectedProviders = {};
    }
    _selectedSourceId = await storage.readSelectedSource();
    await _loadProviders();
    if (_disposed) return;
    await _restoreQueue();
    if (_disposed) return;
    await _prepareRestoredSongQualities();
    if (_disposed) return;
    _bindPlayerListeners();
    notifyListeners();
  }

  String _playbackLogContext(Song? song) =>
      '歌曲: ${song?.title ?? "未知"} / ${song?.artist ?? "未知"}; 音源: ${song?.source ?? "未知"}; 音质: ${_currentQuality ?? "未知"}; 进度: ${player.position}';

  void _bindPlayerListeners() {
    _processingSubscription?.cancel();
    _positionSubscription?.cancel();
    _errorSubscription?.cancel();
    _processingSubscription = player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed &&
          resolvingSong == null &&
          current != null) {
        unawaited(nextTrack(automatic: true));
      }
    });
    _positionSubscription = player.positionStream.listen((position) {
      if (_restoredPlayback || current == null) return;
      _restoredPosition = position;
      _positionSaveTimer ??= Timer(const Duration(seconds: 2), () {
        _positionSaveTimer = null;
        _saveQueue();
      });
    });
    _errorSubscription = player.errorStream.listen((error) {
      DiagnosticLog.instance.record(
        '播放器错误',
        error,
        context: _playbackLogContext(current),
      );
      if (!_disposed) unawaited(_handlePlayerFailure(_playGeneration));
    });
  }

  Future<void> _loadProviders() async {
    final generation = ++_providerLoadGeneration;
    searchProviders = [];
    recommendationProviders = [];
    selectedProvider = null;
    final active = selectedSource;
    if (active == null) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final script = await File('${dir.path}/sources/${active.id}.js')
          .readAsString();
      final providers = CeruManifest.parse(script).providers;
      if (_disposed || generation != _providerLoadGeneration) return;
      recommendationProviders = providers
          .where((p) => p.canListPlaylists)
          .toList();
      searchProviders = providers
          .where((provider) => provider.canSearch)
          .toList();
      final savedProvider = _selectedProviders[active.id];
      selectedProvider =
          searchProviders
              .where((provider) => provider.id == savedProvider)
              .firstOrNull
              ?.id ??
          searchProviders.firstOrNull?.id;
      if (savedProvider != null && selectedProvider != savedProvider) {
        _selectedProviders.remove(active.id);
        if (_storageInitialized) {
          try {
            await storage.saveSelectedProviders(_selectedProviders);
          } catch (_) {
            // Keep available providers usable if stale preference cleanup fails.
          }
        }
      }
    } catch (_) {
      if (generation == _providerLoadGeneration) searchProviders = [];
    }
  }

  Future<(MusicSource, String)> _recommendationSource() async {
    final source = selectedSource;
    if (source == null) throw const FormatException('请先导入澜音插件');
    final dir = await getApplicationSupportDirectory();
    final script = await File('${dir.path}/sources/${source.id}.js')
        .readAsString();
    return (source, script);
  }

  String _recommendationCacheKey({
    required String operation,
    required MusicSource source,
    required String script,
    required String providerId,
    Map<String, dynamic>? ref,
    String? cursor,
  }) => jsonEncode([
    operation,
    source.id,
    source.pluginId,
    source.version,
    script.hashCode,
    providerId,
    ref,
    cursor,
  ]);

  Future<T> _cachedRecommendation<T extends Object>(
    String key,
    Future<T> Function() load,
  ) async {
    final now = DateTime.now();
    _recommendationCache.removeWhere(
      (_, entry) => !entry.expiresAt.isAfter(now),
    );
    final cached = _recommendationCache[key];
    if (cached != null) return cached.value as T;
    final pending = _recommendationRequests[key];
    if (pending != null) return (await pending) as T;

    final generation = _recommendationCacheGeneration;
    final request = load();
    _recommendationRequests[key] = request;
    try {
      final value = await request;
      if (generation == _recommendationCacheGeneration) {
        _recommendationCache[key] = _RecommendationCacheEntry(
          value,
          DateTime.now().add(_recommendationCacheDuration),
        );
        while (_recommendationCache.length > 128) {
          _recommendationCache.remove(_recommendationCache.keys.first);
        }
      }
      return value;
    } finally {
      if (identical(_recommendationRequests[key], request)) {
        _recommendationRequests.remove(key);
      }
    }
  }

  void clearRecommendationCache() {
    _recommendationCacheGeneration++;
    _recommendationCache.clear();
    _recommendationRequests.clear();
  }

  Future<List<Map<String, dynamic>>> recommendationCategories(
    String providerId,
  ) async {
    final (source, script) = await _recommendationSource();
    return _cachedRecommendation(
      _recommendationCacheKey(
        operation: 'categories',
        source: source,
        script: script,
        providerId: providerId,
      ),
      () async {
        final result = await runtime.playlistCategories(
          script: script,
          providerId: providerId,
        );
        if (!sources.any((s) => s.id == source.id)) {
          throw const FormatException('音源已删除');
        }
        return _ceruItems(result);
      },
    );
  }

  Future<(List<PlaylistEntry>, String?)> recommendationPlaylists(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) async {
    final (source, script) = await _recommendationSource();
    return _cachedRecommendation(
      _recommendationCacheKey(
        operation: 'playlists',
        source: source,
        script: script,
        providerId: providerId,
        ref: ref,
        cursor: cursor,
      ),
      () async {
        final result = await runtime.playlistList(
          script: script,
          providerId: providerId,
          resource: ref,
          cursor: cursor,
        );
        if (!sources.any((s) => s.id == source.id)) {
          throw const FormatException('音源已删除');
        }
        return (
          _ceruItems(result)
              .map((item) => PlaylistEntry.fromCeru(item, source.id))
              .where((item) => item.title.isNotEmpty && item.ref['id'] != null)
              .toList(),
          result['nextCursor'] as String?,
        );
      },
    );
  }

  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    String? cursor,
  }) async {
    final source = sources.where((s) => s.id == playlist.sourceId).firstOrNull;
    if (source == null) throw const FormatException('音源已删除');
    final dir = await getApplicationSupportDirectory();
    final script = await File('${dir.path}/sources/${source.id}.js')
        .readAsString();
    final result = await runtime.playlistGet(
      script: script,
      providerId: '${playlist.ref['providerId'] ?? ''}',
      resource: playlist.ref,
      cursor: cursor,
    );
    if (!sources.any((s) => s.id == source.id)) {
      throw const FormatException('音源已删除');
    }
    return (
      _ceruItems(result)
          .map((item) => Song.fromCeru(item, sourceId: source.id))
          .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
          .toList(),
      result['nextCursor'] as String?,
    );
  }

  Future<List<Map<String, dynamic>>> recommendationCharts(
    String providerId,
  ) async {
    final (source, script) = await _recommendationSource();
    return _cachedRecommendation(
      _recommendationCacheKey(
        operation: 'charts',
        source: source,
        script: script,
        providerId: providerId,
      ),
      () async {
        final result = await runtime.chartList(
          script: script,
          providerId: providerId,
        );
        if (!sources.any((s) => s.id == source.id)) {
          throw const FormatException('音源已删除');
        }
        return _ceruItems(result)
            .where((item) => item['ref'] is Map && item['title'] is String)
            .toList();
      },
    );
  }

  Future<(List<Song>, String?)> recommendationChartSongs(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) async {
    final (source, script) = await _recommendationSource();
    final owner = ref['providerId'] is String
        ? ref['providerId'] as String
        : providerId;
    return _cachedRecommendation(
      _recommendationCacheKey(
        operation: 'chartSongs',
        source: source,
        script: script,
        providerId: owner,
        ref: ref,
        cursor: cursor,
      ),
      () async {
        final page = await runtime.chartTracks(
          script: script,
          providerId: owner,
          resource: ref,
          cursor: cursor,
        );
        if (!sources.any((s) => s.id == source.id)) {
          throw const FormatException('音源已删除');
        }
        return (
          _ceruItems(page)
              .map((item) => Song.fromCeru(item, sourceId: source.id))
              .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
              .toList(),
          page['nextCursor'] as String?,
        );
      },
    );
  }

  List<Map<String, dynamic>> _ceruItems(Map<String, dynamic> result) {
    if (result['items'] is! List) throw const FormatException('插件返回的数据无效');
    return (result['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> selectProvider(String id) async {
    if (!searchProviders.any((provider) => provider.id == id)) return;
    selectedProvider = id;
    final source = selectedSource;
    if (source != null) _selectedProviders[source.id] = id;
    _searchGeneration++;
    _resetSearchPages();
    results = [];
    playlistResults = [];
    searching = false;
    playlistSearching = false;
    error = null;
    hasSearched = false;
    searchQuery = null;
    notifyListeners();
    if (_storageInitialized && source != null) {
      await storage.saveSelectedProviders(_selectedProviders);
    }
  }

  void _clearSearch() {
    _searchGeneration++;
    _resetSearchPages();
    results = [];
    playlistResults = [];
    searching = false;
    playlistSearching = false;
    error = null;
    hasSearched = false;
    searchQuery = null;
  }

  void clearSearch() {
    _clearSearch();
    notifyListeners();
  }

  Future<void> _saveSelectedSource() {
    if (!_storageInitialized) return Future.value();
    return storage.saveSelectedSource(_selectedSourceId);
  }

  Future<void> selectSource(MusicSource source) async {
    if (!sources.any(
          (item) => item.id == source.id && item.pluginId.isNotEmpty,
        ) ||
        selectedSource?.id == source.id) {
      return;
    }
    _selectedSourceId = source.id;
    _clearSearch();
    final loading = _loadProviders();
    notifyListeners();
    await Future.wait([_saveSelectedSource(), loading]);
    if (!_disposed) notifyListeners();
  }

  Future<void> search(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) return;
    final generation = ++_searchGeneration;
    _resetSearchPages();
    hasSearched = true;
    searchQuery = query;
    final source = selectedSource;
    if (source == null) {
      error = '请先导入澜音插件';
      results = [];
      playlistResults = [];
      searching = false;
      playlistSearching = false;
      notifyListeners();
      return;
    }
    searching = true;
    playlistSearching = true;
    error = null;
    results = [];
    playlistResults = [];
    notifyListeners();
    try {
      final dir = await getApplicationSupportDirectory();
      final script = await File('${dir.path}/sources/${source.id}.js')
          .readAsString();
      final manifest = CeruManifest.parse(script);
      final searchable = manifest.providers.where((p) => p.canSearch).toList();
      if (searchable.isEmpty) throw const FormatException('插件未提供搜索能力');
      final provider =
          searchable.where((p) => p.id == selectedProvider).firstOrNull ??
          searchable.first;
      // Playlist search is optional and must not delay the track results.
      final playlistFuture = () async {
        try {
          final page = await runtime.searchPlaylists(
            script: script,
            providerId: provider.id,
            query: query,
          );
          if (generation == _searchGeneration && !_disposed) {
            playlistResults = _ceruItems(page)
                .map((item) => PlaylistEntry.fromCeru(item, source.id))
                .where(
                  (item) => item.title.isNotEmpty && item.ref['id'] != null,
                )
                .toList();
            playlistSearchPages.add(playlistResults.toList());
            final cursor = page['nextCursor'];
            playlistSearchNextCursor = cursor is String && cursor.isNotEmpty
                ? cursor
                : null;
            _updatePlaylistSearchTotal(page);
            _playlistSearchScript = script;
            _playlistSearchProviderId = provider.id;
            _playlistSearchSourceId = source.id;
          }
        } catch (_) {
          // Providers may implement track search without playlist search.
        } finally {
          if (generation == _searchGeneration && !_disposed) {
            playlistSearching = false;
            notifyListeners();
          }
        }
      }();
      try {
        final data = await runtime.searchPage(
          script: script,
          providerId: provider.id,
          query: query,
        );
        if (generation == _searchGeneration && !_disposed) {
          results = _ceruItems(data)
              .map((item) => Song.fromCeru(item, sourceId: source.id))
              .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
              .toList();
          _updateSearchTotal(data);
          searchPages.add(results.toList());
          searchNextCursor =
              data['nextCursor'] is String &&
                  (data['nextCursor'] as String).isNotEmpty
              ? data['nextCursor'] as String
              : null;
          _searchScript = script;
          _searchProviderId = provider.id;
          _searchSourceId = source.id;
        }
      } catch (failure) {
        if (generation == _searchGeneration && !_disposed) {
          if (failure is! CeruPluginException) {
            error = '插件搜索失败，请检查网络后重试';
            AppErrors.report(failure, fallback: error);
          }
        }
      } finally {
        if (generation == _searchGeneration && !_disposed) {
          searching = false;
          notifyListeners();
        }
      }
      await playlistFuture;
    } catch (failure) {
      if (generation == _searchGeneration) {
        AppErrors.report(failure, fallback: '插件搜索失败，请检查网络后重试');
        error = '插件搜索失败，请检查网络后重试';
        results = [];
      }
    } finally {
      if (generation == _searchGeneration && !_disposed) {
        searching = false;
        playlistSearching = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMoreSearch() async {
    final cursor = searchNextCursor;
    final script = _searchScript;
    final provider = _searchProviderId;
    final source = _searchSourceId;
    final query = searchQuery;
    if (loadingMoreSearch ||
        cursor == null ||
        script == null ||
        provider == null ||
        source == null ||
        query == null) {
      return;
    }
    final generation = _searchGeneration;
    loadingMoreSearch = true;
    searchMoreError = null;
    notifyListeners();
    try {
      final page = await runtime.searchPage(
        script: script,
        providerId: provider,
        query: query,
        cursor: cursor,
      );
      if (generation != _searchGeneration || _disposed) return;
      final songs = _ceruItems(page)
          .map((item) => Song.fromCeru(item, sourceId: source))
          .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
          .toList();
      final next = page['nextCursor'];
      if (next == cursor ||
          (next is String && _usedSearchCursors.contains(next)) ||
          (songs.isEmpty && next is String && next.isNotEmpty)) {
        throw const FormatException('插件返回了无效的分页游标');
      }
      _updateSearchTotal(page);
      _usedSearchCursors.add(cursor);
      if (songs.isNotEmpty) {
        searchPages.add(songs);
        results = [...results, ...songs];
      }
      searchNextCursor = next is String && next.isNotEmpty ? next : null;
    } catch (_) {
      if (generation == _searchGeneration && !_disposed) {
        searchMoreError = '加载失败，请重试';
      }
    } finally {
      if (generation == _searchGeneration && !_disposed) {
        loadingMoreSearch = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMorePlaylistSearch() async {
    final cursor = playlistSearchNextCursor;
    final script = _playlistSearchScript;
    final provider = _playlistSearchProviderId;
    final source = _playlistSearchSourceId;
    final query = searchQuery;
    if (loadingMorePlaylistSearch ||
        cursor == null ||
        script == null ||
        provider == null ||
        source == null ||
        query == null) {
      return;
    }
    final generation = _searchGeneration;
    loadingMorePlaylistSearch = true;
    playlistSearchMoreError = null;
    notifyListeners();
    try {
      final page = await runtime.searchPlaylists(
        script: script,
        providerId: provider,
        query: query,
        cursor: cursor,
      );
      if (generation != _searchGeneration || _disposed) return;
      final playlists = _ceruItems(page)
          .map((item) => PlaylistEntry.fromCeru(item, source))
          .where((item) => item.title.isNotEmpty && item.ref['id'] != null)
          .toList();
      final next = page['nextCursor'];
      if (next == cursor ||
          (next is String && _usedPlaylistSearchCursors.contains(next)) ||
          (playlists.isEmpty && next is String && next.isNotEmpty)) {
        throw const FormatException('插件返回了无效的分页游标');
      }
      _updatePlaylistSearchTotal(page);
      _usedPlaylistSearchCursors.add(cursor);
      if (playlists.isNotEmpty) {
        playlistSearchPages.add(playlists);
        playlistResults = [...playlistResults, ...playlists];
      }
      playlistSearchNextCursor = next is String && next.isNotEmpty
          ? next
          : null;
    } catch (_) {
      if (generation == _searchGeneration && !_disposed) {
        playlistSearchMoreError = '加载失败，请重试';
      }
    } finally {
      if (generation == _searchGeneration && !_disposed) {
        loadingMorePlaylistSearch = false;
        notifyListeners();
      }
    }
  }

  Future<(List<int>, CeruManifest)?> _pickSourceFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['js'],
    );
    if (file == null) return null;
    final size = await file.length();
    if (size != null && size > maxSourceBytes) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > maxSourceBytes) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    return (bytes, CeruManifest.parse(utf8.decode(bytes)));
  }

  MusicSource _sourceFromManifest(String id, CeruManifest manifest) =>
      MusicSource(
        id: id,
        name: manifest.name,
        version: manifest.version,
        author: manifest.author,
        pluginId: manifest.id,
        qualities: _manifestQualities(manifest),
        platforms: manifest.providers,
        providers: manifest.providers
            .where((provider) => provider.canSearch)
            .map((provider) => provider.name)
            .toList(),
      );

  Future<SourceImportResult> importSource({
    String? url,
    required Future<bool> Function(
      MusicSource existing,
      CeruManifest incoming,
      bool isLower,
    )
    confirmReplacement,
  }) async {
    final picked = url == null
        ? await _pickSourceFile()
        : await () async {
            final bytes = await downloadSource(url);
            return (bytes, CeruManifest.parse(utf8.decode(bytes)));
          }();
    if (picked == null) return SourceImportResult.cancelled;
    final (bytes, manifest) = picked;
    final existing = sources
        .where((source) => source.pluginId == manifest.id)
        .firstOrNull;
    if (existing != null) {
      final comparison = compareSourceVersions(
        manifest.version,
        existing.version,
      );
      if (comparison == 0 ||
          (comparison == null &&
              manifest.version.isNotEmpty &&
              manifest.version == existing.version)) {
        return SourceImportResult.sameVersion;
      }
      final replaced = await _replaceSource(existing, bytes, manifest, (
        incoming,
      ) async {
        if (comparison != null && comparison > 0) return true;
        return confirmReplacement(
          existing,
          incoming,
          comparison != null && comparison < 0,
        );
      });
      return replaced
          ? SourceImportResult.replaced
          : SourceImportResult.cancelled;
    }
    if (_disposed) return SourceImportResult.cancelled;
    if (sources.any((source) => source.pluginId == manifest.id)) {
      throw const FormatException('该音源已导入，请重试');
    }
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/sources',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$id.js').writeAsBytes(bytes, flush: true);
    final hadSource = selectedSource != null;
    sources = [...sources, _sourceFromManifest(id, manifest)];
    await _saveSources();
    if (!hadSource) {
      _selectedSourceId = id;
      await _saveSelectedSource();
      await _loadProviders();
    }
    notifyListeners();
    return SourceImportResult.imported;
  }

  Future<SourceUpdateResult> updateSource(
    MusicSource source, {
    required Future<bool> Function(CeruManifest manifest) confirm,
  }) async {
    if (source.pluginId.isEmpty) throw const FormatException('该音源不支持在线更新');
    final dir = await getApplicationSupportDirectory();
    final script = await File('${dir.path}/sources/${source.id}.js')
        .readAsString();
    final result = await runtime.checkUpdate(script: script);
    if (result['failed'] == true) {
      throw const CeruPluginException('检查音源更新失败，请稍后重试');
    }
    final update = result['update'];
    if (update == null) {
      if (result['requested'] != true) {
        throw const FormatException('该音源未提供在线更新');
      }
      return SourceUpdateResult.upToDate;
    }
    if (update is! Map ||
        update['url'] is! String ||
        update['version'] is! String ||
        (update['url'] as String).isEmpty ||
        (update['version'] as String).isEmpty) {
      throw const FormatException('音源返回的更新信息无效');
    }
    if (update['version'] == source.version) return SourceUpdateResult.upToDate;
    final bytes = await runtime.downloadUpdate(update['url'] as String);
    if (bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
      throw const FormatException('音源更新文件大小无效');
    }
    final manifest = CeruManifest.parse(utf8.decode(bytes));
    if (manifest.version != update['version']) {
      throw const FormatException('音源更新版本与声明不一致');
    }
    final applied = await _replaceSource(source, bytes, manifest, confirm);
    return applied ? SourceUpdateResult.updated : SourceUpdateResult.cancelled;
  }

  Future<bool> _replaceSource(
    MusicSource source,
    List<int> bytes,
    CeruManifest manifest,
    Future<bool> Function(CeruManifest manifest) confirm,
  ) async {
    if (source.pluginId.isEmpty || manifest.id != source.pluginId) {
      throw const FormatException('所选文件与当前音源不匹配');
    }
    if (!await confirm(manifest) || _disposed) return false;
    if (!sources.any(
      (item) => item.id == source.id && item.pluginId == source.pluginId,
    )) {
      throw const FormatException('音源已删除');
    }
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/sources',
    );
    await dir.create(recursive: true);
    final temporary = File(
      '${dir.path}/${source.id}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (_disposed ||
          !sources.any(
            (item) => item.id == source.id && item.pluginId == source.pluginId,
          )) {
        return false;
      }
      await temporary.rename('${dir.path}/${source.id}.js');
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    final updated = _sourceFromManifest(source.id, manifest);
    sources = [
      for (final item in sources)
        if (item.id == source.id) updated else item,
    ];
    final preferences = _platformQualities[source.id];
    if (preferences != null) {
      preferences.removeWhere(
        (id, quality) => !updated.platforms.any(
          (provider) =>
              provider.id == id &&
              provider.canResolve &&
              provider.qualities.contains(quality),
        ),
      );
      if (preferences.isEmpty) _platformQualities.remove(source.id);
      if (_storageInitialized) {
        await storage.savePlatformQualities(_platformQualities);
      }
    }
    await _saveSources();
    if (selectedSource?.id == source.id) {
      _clearSearch();
      await _loadProviders();
    }
    if (!_disposed) notifyListeners();
    return true;
  }

  Future<void> removeSource(MusicSource source) async {
    final wasSelected = selectedSource?.id == source.id;
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/sources/${source.id}.js');
    if (await file.exists()) await file.delete();
    sources = sources.where((item) => item.id != source.id).toList();
    await _saveSources();
    _platformQualities.remove(source.id);
    _selectedProviders.remove(source.id);
    if (_storageInitialized) {
      await Future.wait([
        storage.savePlatformQualities(_platformQualities),
        storage.saveSelectedProviders(_selectedProviders),
      ]);
    }
    if (wasSelected) {
      _selectedSourceId = selectedSource?.id;
      _clearSearch();
      final loading = _loadProviders();
      notifyListeners();
      await Future.wait([_saveSelectedSource(), loading]);
    }
    notifyListeners();
  }

  Future<void> _saveSources() => _storageInitialized
      ? storage.saveSources(sources.map((s) => jsonEncode(s.toJson())).toList())
      : Future.value();

  List<Song> _uniqueSongs(Iterable<Song> songs) {
    final result = <Song>[];
    final seen = <(String, String, String?)>{};
    for (final song in songs) {
      if (seen.add((song.id, song.source, song.sourceId))) result.add(song);
    }
    return result;
  }

  Future<void> _restoreQueue() async {
    try {
      final data = await storage.readPlaybackQueue();
      if (data == null || _disposed) return;
      if (data['version'] != 1) return;
      queue = _uniqueSongs(
        LocalPlaylist.fromJson({
          'id': 'queue',
          'name': '',
          'songs': data['songs'],
        }).songs,
      );
      final localIds = data['localDownloadIds'];
      if (localIds is List) {
        final ids = localIds.whereType<String>().toSet();
        _localDownloads = {
          for (final task in downloads.tasks)
            if (ids.contains(task.id)) _songKey(task.song): task,
        };
        for (var i = 0; i < queue.length; i++) {
          final task = _localDownloads[_songKey(queue[i])];
          if (task != null) {
            final cover = await downloads.coverFor(task);
            queue[i] = queue[i].withCover(cover?.uri.toString());
          }
        }
      }
      final savedNormal = data['normalSongs'];
      _normalQueue = savedNormal is List
          ? _uniqueSongs(
              LocalPlaylist.fromJson({
                'id': 'normal',
                'name': '',
                'songs': savedNormal,
              }).songs,
            )
          : [];
      final index = data['index'] as int? ?? -1;
      queueIndex = index >= 0 && index < queue.length ? index : -1;
      current = queueIndex < 0 ? null : queue[queueIndex];
      final detached = data['detachedCurrent'];
      if (queueIndex < 0 && detached is Map) {
        final songs = LocalPlaylist.fromJson({
          'id': 'current',
          'name': '',
          'songs': [detached],
        }).songs;
        if (songs.isNotEmpty) {
          current = songs.first;
          _detachedCurrent = true;
        }
      }
      final storedMode = data['mode'] as String?;
      final mode = storedMode == 'repeatAll' ? 'sequential' : storedMode;
      playbackMode =
          PlaybackMode.values
              .where((value) => value.name == mode)
              .firstOrNull ??
          PlaybackMode.sequential;
      playbackCount = (data['playbackCount'] as int? ?? 2).clamp(2, 999);
      _completedPlaybackCount = (data['completedPlaybackCount'] as int? ?? 0)
          .clamp(0, playbackCount - 1);
      _restoredPosition = Duration(
        milliseconds: (data['positionMs'] as int? ?? 0).clamp(0, 1 << 31),
      );
      _restoredPlayback = current != null;
      final removed = data['removedSongs'];
      if (removed is List) {
        _removedRemoteSongs.addAll(
          LocalPlaylist.fromJson({
            'id': 'removed',
            'name': '',
            'songs': removed,
          }).songs,
        );
      }
      final playlist = data['playlist'];
      if (playlist is Map && playlist['sourceId'] is String) {
        _queuePlaylist = PlaylistEntry.fromCeru(
          Map<String, dynamic>.from(playlist),
          playlist['sourceId'] as String,
        );
        queueCursor = data['cursor'] as String?;
      }
      _playlistSession =
          data['playlistSession'] == true || _queuePlaylist != null;
      _localQueuePlaylistId = data['localPlaylistId'] as String?;
      if (_playlistSession) {
        _knownPlaylistSongs.addAll(queue.map(_songKey));
        _knownPlaylistSongs.addAll(_removedRemoteSongs.map(_songKey));
        final known = data['knownPlaylistSongs'];
        if (known is List) {
          for (final key in known) {
            if (key is List &&
                key.length == 3 &&
                key[0] is String &&
                key[1] is String &&
                (key[2] == null || key[2] is String)) {
              _knownPlaylistSongs.add((
                key[0] as String,
                key[1] as String,
                key[2] as String?,
              ));
            }
          }
        }
      } else {
        _normalQueue = List.of(queue);
      }
      if (current != null) {
        _shuffleHistory.add(current!);
        _shuffleHistoryIndex = 0;
      }
    } catch (_) {
      queue = [];
      current = null;
      queueIndex = -1;
      _queuePlaylist = null;
      queueCursor = null;
    }
  }

  Future<void> _saveQueue() {
    if (!_storageInitialized) return Future.value();
    final snapshot = {
      'version': 1,
      'localDownloadIds': _localDownloads.values
          .map((task) => task.id)
          .toList(),
      'songs': LocalPlaylist(
        id: 'queue',
        name: '',
        songs: queue,
      ).toJson()['songs'],
      'index': queueIndex,
      'normalSongs': LocalPlaylist(
        id: 'normal',
        name: '',
        songs: _playlistSession ? _normalQueue : queue,
      ).toJson()['songs'],
      'playlistSession': _playlistSession,
      'knownPlaylistSongs': _knownPlaylistSongs
          .map((key) => [key.$1, key.$2, key.$3])
          .toList(),
      'localPlaylistId': _localQueuePlaylistId,
      'detachedCurrent': _detachedCurrent && current != null
          ? (LocalPlaylist(
                      id: 'current',
                      name: '',
                      songs: [current!],
                    ).toJson()['songs']
                    as List)
                .single
          : null,
      'positionMs': _restoredPosition.inMilliseconds,
      'mode': playbackMode.name,
      'playbackCount': playbackCount,
      'completedPlaybackCount': _completedPlaybackCount,
      'playlist': _queuePlaylist?.toJson(),
      'cursor': queueCursor,
      'removedSongs': LocalPlaylist(
        id: 'removed',
        name: '',
        songs: _removedRemoteSongs,
      ).toJson()['songs'],
    };
    return storage.savePlaybackQueue(snapshot).catchError((Object _) {
      if (!_disposed) {
        playbackError = '保存播放列表失败';
        notifyListeners();
      }
    });
  }

  void setPlaybackMode(PlaybackMode mode) {
    playbackMode = mode;
    _completedPlaybackCount = 0;
    _shuffleHistory.clear();
    if (current != null) _shuffleHistory.add(current!);
    _shuffleHistoryIndex = _shuffleHistory.length - 1;
    notifyListeners();
    unawaited(_saveQueue());
  }

  void setPlaybackCount(int count) {
    if (count < 2 || count > 999) return;
    playbackCount = count;
    setPlaybackMode(PlaybackMode.repeatCount);
  }

  Future<void> play(
    Song song, {
    List<Song>? songs,
    PlaylistEntry? playlist,
    String? cursor,
    String? localPlaylistId,
    Map<(String, String, String?), DownloadTask>? localDownloads,
  }) async {
    _localDownloads = localDownloads ?? const {};
    final newPlaylistSession = playlist != null || localPlaylistId != null;
    if (newPlaylistSession && !_playlistSession) _normalQueue = List.of(queue);
    final list = _uniqueSongs(
      songs != null && songs.any((item) => sameSong(item, song))
          ? songs
          : [song],
    );
    final generation = ++_queueGeneration;
    ++_playGeneration;
    _cancelPlayRequest();
    _queuePageRequest = null;
    _waitingForNext = false;
    _pendingRemovedIndex = null;
    queueLoading = false;
    queueLoadError = null;
    _removedRemoteSongs.clear();
    _queuePlaylist = playlist;
    _playlistSession = newPlaylistSession;
    _localQueuePlaylistId = localPlaylistId;
    _knownPlaylistSongs
      ..clear()
      ..addAll(
        newPlaylistSession ? list.map(_songKey) : <(String, String, String?)>[],
      );
    _detachedCurrent = false;
    _detachedPlayGeneration = null;
    queueCursor = playlist == null ? null : cursor;
    queue = list;
    failedQueueIndex = -1;
    resolvingSong = null;
    playbackError = null;
    ++_lyricsGeneration;
    lyrics = [];
    lyricsLoading = false;
    lyricsError = null;
    _restoredPlayback = false;
    _restoredPosition = Duration.zero;
    _shuffleHistory.clear();
    _shuffleHistoryIndex = -1;
    if (_disposed || generation != _queueGeneration) return;
    final index = list.indexWhere((item) => sameSong(item, song));
    await playQueueIndex(index);
  }

  /// Plays a downloaded song directly from its local file.
  ///
  /// Other playable downloads become the queue so next/previous stay local too.
  /// Returns false when the file is gone, after refreshing its status.
  Future<bool> playDownload(DownloadTask task) async {
    await downloads.load();
    if (!await downloads.ensureAccess(task.directory)) {
      throw const DownloadDirectoryUnavailable();
    }
    if (_disposed) return false;
    final local = <(String, String, String?), DownloadTask>{};
    final songs = <Song>[];
    for (final item in downloads.tasks) {
      final candidate = _songKey(item.song) == _songKey(task.song)
          ? task
          : item;
      if (candidate.status != DownloadStatus.completed &&
          candidate.status != DownloadStatus.missing) {
        continue;
      }
      try {
        if (!await downloads.verifyFile(candidate)) continue;
      } on DownloadDirectoryUnavailable {
        if (identical(candidate, task)) rethrow;
        continue;
      }
      final key = _songKey(candidate.song);
      if (local.containsKey(key)) continue;
      local[key] = candidate;
      final cover = await downloads.coverFor(candidate);
      if (_disposed) return false;
      songs.add(candidate.song.withCover(cover?.uri.toString()));
    }
    final target = local[_songKey(task.song)];
    if (target == null) {
      await downloads.verifyFile(task);
      return false;
    }
    final selected = songs.firstWhere(
      (song) => _songKey(song) == _songKey(task.song),
    );
    await play(selected, songs: songs, localDownloads: local);
    return true;
  }

  /// Adds a downloaded song while keeping its local file as the playback source.
  int addDownloadToQueue(DownloadTask task) {
    _localDownloads = {..._localDownloads, _songKey(task.song): task};
    final index = addToQueue(task.song);
    // addToQueue may leave an existing queue unchanged, but the chosen local
    // download still needs to be persisted.
    unawaited(_saveQueue());
    return index;
  }

  int addToQueue(
    Song song, {
    bool next = false,
    PlaylistEntry? playlist,
    String? localPlaylistId,
  }) {
    var switched = false;
    if (_playlistSession) {
      final belongs =
          _knownPlaylistSongs.contains(_songKey(song)) ||
          (playlist != null &&
              _queuePlaylist != null &&
              _samePlaylist(_queuePlaylist!, playlist)) ||
          (localPlaylistId != null && localPlaylistId == _localQueuePlaylistId);
      if (belongs) {
        _knownPlaylistSongs.add(_songKey(song));
      } else {
        _switchToNormalQueue();
        switched = true;
      }
    }
    var index = queue.indexWhere((item) => sameSong(item, song));
    if (index >= 0 && (!next || index == queueIndex)) {
      if (switched) {
        notifyListeners();
        unawaited(_saveQueue());
      }
      return index;
    }
    final failedSong = failedQueueIndex >= 0 && failedQueueIndex < queue.length
        ? queue[failedQueueIndex]
        : null;
    final updated = List<Song>.of(queue);
    if (index >= 0) {
      updated.removeAt(index);
      if (index < queueIndex) queueIndex--;
    }
    index = next && (queueIndex >= 0 || _detachedCurrent)
        ? queueIndex + 1
        : updated.length;
    updated.insert(index, song);
    queue = updated;
    if (failedSong != null) {
      failedQueueIndex = queue.indexWhere((item) => sameSong(item, failedSong));
    }
    _removedRemoteSongs.removeWhere((item) => sameSong(item, song));
    notifyListeners();
    unawaited(_saveQueue());
    return index;
  }

  Future<void> shuffleQueue() async {
    if (queue.length < 2) return;

    final activeSong = resolvingSong ?? current;
    final activeIndex = activeSong == null
        ? -1
        : queue.indexWhere((song) => sameSong(song, activeSong));
    final failedSong = failedQueueIndex >= 0 && failedQueueIndex < queue.length
        ? queue[failedQueueIndex]
        : null;
    final shuffled = List<Song>.of(queue);
    final pinnedSong = activeIndex >= 0 ? shuffled.removeAt(activeIndex) : null;
    final previousOrder = List<Song>.of(shuffled);
    shuffled.shuffle(_random);
    if (shuffled.length > 1 &&
        List.generate(
          shuffled.length,
          (index) => index,
        ).every((index) => sameSong(shuffled[index], previousOrder[index]))) {
      final first = shuffled[0];
      shuffled[0] = shuffled[1];
      shuffled[1] = first;
    }
    if (pinnedSong != null) shuffled.insert(0, pinnedSong);

    queue = shuffled;
    queueIndex = current == null
        ? -1
        : queue.indexWhere((song) => sameSong(song, current!));
    failedQueueIndex = failedSong == null
        ? -1
        : queue.indexWhere((song) => sameSong(song, failedSong));
    notifyListeners();
    await _saveQueue();
  }

  Future<void> removeQueueIndex(int index) async {
    if (index < 0 || index >= queue.length) return;
    final removed = queue[index];
    if (_pendingRemovedIndex != null && index < _pendingRemovedIndex!) {
      _pendingRemovedIndex = _pendingRemovedIndex! - 1;
    }
    if (_queuePlaylist != null) _removedRemoteSongs.add(removed);
    final wasCurrent = index == queueIndex;
    final wasResolving =
        resolvingSong != null && sameSong(removed, resolvingSong!);
    if (wasCurrent || wasResolving) {
      ++_playGeneration;
      _cancelPlayRequest();
      resolvingSong = null;
      playbackError = null;
      failedQueueIndex = -1;
    } else if (failedQueueIndex == index) {
      failedQueueIndex = -1;
      playbackError = null;
    } else if (failedQueueIndex > index) {
      failedQueueIndex--;
    }
    queue = List<Song>.of(queue)..removeAt(index);
    final removedBeforeHistory = _shuffleHistory
        .take(_shuffleHistoryIndex + 1)
        .where((song) => sameSong(song, removed))
        .length;
    _shuffleHistory.removeWhere((song) => sameSong(song, removed));
    _shuffleHistoryIndex -= removedBeforeHistory;
    _shuffleHistoryIndex = _shuffleHistoryIndex.clamp(
      -1,
      _shuffleHistory.length - 1,
    );
    if (wasCurrent) {
      final generation = _playGeneration;
      final queueGeneration = _queueGeneration;
      current = null;
      queueIndex = -1;
      _restoredPosition = Duration.zero;
      _restoredPlayback = false;
      await player.stop();
      if (_disposed ||
          generation != _playGeneration ||
          queueGeneration != _queueGeneration) {
        return;
      }
      if (index < queue.length) {
        await playQueueIndex(index);
      } else if (queueCursor != null) {
        _pendingRemovedIndex = index;
        await retryQueueLoading();
        if (current == null &&
            generation == _playGeneration &&
            queueGeneration == _queueGeneration &&
            queueLoadError == null) {
          if (index < queue.length) {
            _pendingRemovedIndex = null;
            await playQueueIndex(index);
          } else if (queueCursor != null) {
            await recoverQueueLoading();
          } else {
            _pendingRemovedIndex = null;
          }
        }
      }
    } else if (index < queueIndex) {
      queueIndex--;
    }
    if (!_disposed) {
      notifyListeners();
      unawaited(_prefetchQueue());
    }
    await _saveQueue();
  }

  Future<void> clearQueueExceptCurrent() async {
    final activeSongs = _uniqueSongs([?current, ?resolvingSong]);
    if (activeSongs.isEmpty) return clearQueue();

    final failedSong = failedQueueIndex >= 0 && failedQueueIndex < queue.length
        ? queue[failedQueueIndex]
        : null;
    ++_queueGeneration;
    _queuePageRequest = null;
    _waitingForNext = false;
    _pendingRemovedIndex = null;
    queue = activeSongs;
    queueIndex = current == null
        ? -1
        : queue.indexWhere((song) => sameSong(song, current!));
    failedQueueIndex = failedSong == null
        ? -1
        : queue.indexWhere((song) => sameSong(song, failedSong));
    if (failedQueueIndex < 0 && resolvingSong == null) playbackError = null;
    _queuePlaylist = null;
    _localQueuePlaylistId = null;
    _knownPlaylistSongs.clear();
    _detachedCurrent = false;
    _detachedPlayGeneration = null;
    queueCursor = null;
    queueLoading = false;
    queueLoadError = null;
    _shuffleHistory
      ..clear()
      ..addAll(activeSongs);
    _shuffleHistoryIndex = current == null ? -1 : queueIndex;
    _removedRemoteSongs.clear();
    notifyListeners();
    await _saveQueue();
  }

  Future<void> clearQueue() async {
    final wasPlaylist = _playlistSession;
    ++_queueGeneration;
    ++_playGeneration;
    _cancelPlayRequest();
    ++_lyricsGeneration;
    _queuePageRequest = null;
    _waitingForNext = false;
    _pendingRemovedIndex = null;
    queue = [];
    current = null;
    queueIndex = -1;
    failedQueueIndex = -1;
    resolvingSong = null;
    playbackError = null;
    lyrics = [];
    lyricsLoading = false;
    _queuePlaylist = null;
    _playlistSession = wasPlaylist;
    _localQueuePlaylistId = null;
    _knownPlaylistSongs.clear();
    if (!wasPlaylist) _normalQueue = [];
    _detachedCurrent = false;
    _detachedPlayGeneration = null;
    queueCursor = null;
    queueLoading = false;
    queueLoadError = null;
    _restoredPlayback = false;
    _restoredPosition = Duration.zero;
    _shuffleHistory.clear();
    _shuffleHistoryIndex = -1;
    _removedRemoteSongs.clear();
    notifyListeners();
    await player.stop();
    await _saveQueue();
  }

  Future<void> retryQueueLoading() async {
    if (queueCursor == null || _queuePlaylist == null) return;
    if (_queuePageRequest != null) return _queuePageRequest;
    final generation = _queueGeneration;
    final cursor = queueCursor!;
    final playlist = _queuePlaylist!;
    queueLoading = true;
    queueLoadError = null;
    notifyListeners();
    final request = () async {
      try {
        final (songs, next) = await playlistSongs(playlist, cursor: cursor);
        if (_disposed || generation != _queueGeneration) return;
        if (next == cursor) throw const FormatException('歌单分页游标未变化');
        _knownPlaylistSongs.addAll(songs.map(_songKey));
        final additions = songs.where(
          (song) => !_removedRemoteSongs.any((item) => sameSong(item, song)),
        );
        queue = _uniqueSongs([...queue, ...additions]);
        queueCursor = next;
        await _saveQueue();
      } catch (failure) {
        if (!_disposed && generation == _queueGeneration) {
          queueLoadError = failure is CeruPluginException ? '' : '加载更多歌曲失败，请重试';
          AppErrors.report(failure, fallback: '加载更多歌曲失败，请重试');
        }
      } finally {
        if (!_disposed && generation == _queueGeneration) {
          queueLoading = false;
          _queuePageRequest = null;
          notifyListeners();
        }
      }
    }();
    _queuePageRequest = request;
    return request;
  }

  Future<void> recoverQueueLoading() async {
    await retryQueueLoading();
    final pendingIndex = _pendingRemovedIndex;
    if (!_disposed &&
        queueLoadError == null &&
        pendingIndex != null &&
        current == null) {
      if (pendingIndex < queue.length) {
        _pendingRemovedIndex = null;
        await playQueueIndex(pendingIndex);
      } else if (queueCursor != null) {
        await recoverQueueLoading();
      } else {
        _pendingRemovedIndex = null;
      }
      return;
    }
    if (_waitingForNext && queueLoadError == null && !_disposed) {
      await nextTrack(automatic: true);
    }
  }

  Future<void> _prefetchQueue() async {
    while (!_disposed &&
        queueIndex >= 0 &&
        queueCursor != null &&
        queueLoadError == null &&
        queue.length - queueIndex - 1 <= 3) {
      final generation = _queueGeneration;
      await retryQueueLoading();
      if (generation != _queueGeneration) return;
    }
  }

  Future<void> nextTrack({bool automatic = false}) =>
      iosPlaybackTask.run(() => _requestNextTrack(automatic: automatic));

  Future<void> _requestNextTrack({bool automatic = false}) {
    final pending = _manualPageSkip;
    if (!automatic && pending != null) {
      if (_manualSkipPlayGeneration == _playGeneration) {
        _pendingManualNext++;
        return pending;
      }
      _cancelManualPageSkip();
    }
    return _nextTrack(automatic: automatic);
  }

  void _cancelManualPageSkip() {
    _manualSkipGeneration++;
    _pendingManualNext = 0;
    _manualPageSkip = null;
  }

  Future<void> _queueManualPageSkips() {
    final skipGeneration = ++_manualSkipGeneration;
    final queueGeneration = _queueGeneration;
    final waitingSong = resolvingSong;
    Future<void>? interruptedLoad;
    if (waitingSong != null) {
      ++_playGeneration;
      _cancelPlayRequest();
      interruptedLoad = _interruptSourceLoad();
    }
    _manualSkipPlayGeneration = _playGeneration;
    _pendingManualNext = 1;
    final request = () async {
      Future<void>? latestPlayback;
      try {
        if (interruptedLoad != null) {
          await interruptedLoad;
          if (_disposed ||
              skipGeneration != _manualSkipGeneration ||
              queueGeneration != _queueGeneration ||
              _manualSkipPlayGeneration != _playGeneration) {
            return;
          }
        }
        while (_pendingManualNext > 0 &&
            !_disposed &&
            skipGeneration == _manualSkipGeneration) {
          while (_navigationIndex >= queue.length - 1 && queueCursor != null) {
            if (queueLoadError != null) return;
            await retryQueueLoading();
            if (_disposed ||
                skipGeneration != _manualSkipGeneration ||
                queueGeneration != _queueGeneration ||
                _manualSkipPlayGeneration != _playGeneration ||
                queueLoadError != null) {
              return;
            }
          }
          _pendingManualNext--;
          latestPlayback = _nextTrack();
          _manualSkipPlayGeneration = _playGeneration;
        }
        if (skipGeneration == _manualSkipGeneration) {
          _manualPageSkip = null;
        }
        if (latestPlayback != null) await latestPlayback;
      } finally {
        if (skipGeneration == _manualSkipGeneration) {
          _pendingManualNext = 0;
          _manualPageSkip = null;
          if (waitingSong != null &&
              identical(resolvingSong, waitingSong) &&
              _manualSkipPlayGeneration == _playGeneration) {
            resolvingSong = null;
            if (!_disposed) notifyListeners();
          }
        }
      }
    }();
    _manualPageSkip = request;
    return request;
  }

  Future<void> _nextTrack({bool automatic = false}) async {
    var navigationIndex = _navigationIndex;
    if (navigationIndex < 0 && !_detachedCurrent) return;
    if (automatic && resolvingSong != null) return;
    if (automatic &&
        playbackMode == PlaybackMode.repeatCount &&
        _completedPlaybackCount + 1 < playbackCount) {
      _completedPlaybackCount++;
      await player.seek(Duration.zero);
      unawaited(_saveQueue());
      unawaited(player.play());
      unawaited(_recordPlayCount(current!).catchError((Object _) {}));
      return;
    }
    if (automatic && playbackMode == PlaybackMode.repeatOne) {
      await player.seek(Duration.zero);
      unawaited(player.play());
      unawaited(_recordPlayCount(current!).catchError((Object _) {}));
      return;
    }
    if (_detachedCurrent && navigationIndex < 0) {
      if (queue.isNotEmpty) await playQueueIndex(0);
      return;
    }
    if (navigationIndex >= queue.length - 1 && queueCursor != null) {
      if (automatic) _waitingForNext = true;
      if (queueLoadError != null) return;
      if (!automatic) return _queueManualPageSkips();
      final generation = _queueGeneration;
      final playGeneration = _playGeneration;
      await retryQueueLoading();
      if (_disposed ||
          generation != _queueGeneration ||
          playGeneration != _playGeneration ||
          queueLoadError != null) {
        return;
      }
      navigationIndex = _navigationIndex;
      if (navigationIndex >= queue.length - 1 && queueCursor != null) {
        return nextTrack(automatic: automatic);
      }
    }
    _waitingForNext = false;
    int next;
    if (playbackMode == PlaybackMode.shuffle && queue.length > 1) {
      if (_shuffleHistoryIndex + 1 < _shuffleHistory.length) {
        final song = _shuffleHistory[++_shuffleHistoryIndex];
        next = queue.indexWhere((item) => sameSong(item, song));
      } else {
        next = _random.nextInt(queue.length - 1);
        if (next >= navigationIndex) next++;
      }
    } else {
      next = navigationIndex + 1;
      if (next >= queue.length) {
        next = 0;
      }
    }
    if (next >= 0 && next < queue.length) await playQueueIndex(next);
  }

  Future<void> previousTrack() => iosPlaybackTask.run(_previousTrack);

  Future<void> _previousTrack() async {
    _cancelManualPageSkip();
    final navigationIndex = _navigationIndex;
    if (_detachedCurrent && navigationIndex < 0) {
      if (queue.isNotEmpty) await playQueueIndex(queue.length - 1);
      return;
    }
    if (navigationIndex < 0) return;
    if (playbackMode == PlaybackMode.shuffle) {
      if (_shuffleHistoryIndex <= 0) return;
      final previous = _shuffleHistory[--_shuffleHistoryIndex];
      final index = queue.indexWhere((song) => sameSong(song, previous));
      if (index >= 0) await playQueueIndex(index);
      return;
    }
    if (navigationIndex == 0 && playbackMode == PlaybackMode.sequential) {
      final generation = _queueGeneration;
      final playGeneration = _playGeneration;
      while (queueCursor != null) {
        if (queueLoadError != null) return;
        await retryQueueLoading();
        if (_disposed ||
            generation != _queueGeneration ||
            playGeneration != _playGeneration ||
            playbackMode != PlaybackMode.sequential ||
            queueLoadError != null) {
          return;
        }
      }
    }
    final index = navigationIndex > 0
        ? navigationIndex - 1
        : (playbackMode == PlaybackMode.repeatAll ||
                  playbackMode == PlaybackMode.sequential
              ? queue.length - 1
              : -1);
    if (index >= 0) await playQueueIndex(index);
  }

  Future<void> playQueueIndex(int index, {Duration? position}) async {
    if (index < 0 || index >= queue.length) return;
    _pendingRemovedIndex = null;
    _waitingForNext = false;
    await _playSong(queue[index], index, position: position);
  }

  Future<void> _playSong(
    Song song,
    int index, {
    Duration? position,
    String? requestedQuality,
    bool startPlaying = true,
    bool preserveQualityAttempts = false,
    bool preservePlatformAttempts = false,
  }) async {
    if (!preserveQualityAttempts && !preservePlatformAttempts) {
      _attemptedPlatforms.clear();
      _platformFallbackOriginal = song;
    }
    if (song.sourceId != null) {
      _attemptedPlatforms.add((song.sourceId!, song.source));
    }
    if (!preserveQualityAttempts) {
      final keepQualities =
          requestedQuality != null &&
          _qualitySong != null &&
          sameSong(_qualitySong!, song) &&
          _songQualities.contains(requestedQuality);
      _qualitySong = song;
      if (!keepQualities) _songQualities = [];
      _currentQuality = keepQualities ? requestedQuality : null;
      _qualityAnchor = null;
      _unavailableQuality = null;
      _attemptedQualities.clear();
    }
    _qualityStartPlaying = startPlaying;
    _loadingPlaybackPosition = position ?? Duration.zero;
    final generation = ++_playGeneration;
    _cancelPlayRequest();
    final cancellation = CeruCancellationToken();
    _playCancellation = cancellation;
    final previousSong = current;
    final changedSong = previousSong == null || !sameSong(previousSong, song);
    if (!preserveQualityAttempts && index >= 0) {
      queueIndex = queue.indexWhere((item) => sameSong(item, song));
      _detachedCurrent = false;
      _detachedPlayGeneration = null;
    }
    if (changedSong) {
      current = song;
      queueIndex = index < 0
          ? -1
          : queue.indexWhere((item) => sameSong(item, song));
      _detachedCurrent = index < 0;
      _detachedPlayGeneration = null;
      _restoredPlayback = true;
      _restoredPosition = position ?? Duration.zero;
      _completedPlaybackCount = 0;
    }
    failedQueueIndex = index;
    resolvingSong = song;
    playbackError = null;
    if (_shuffleHistoryIndex < 0 ||
        _shuffleHistoryIndex >= _shuffleHistory.length ||
        !sameSong(_shuffleHistory[_shuffleHistoryIndex], song)) {
      if (_shuffleHistoryIndex + 1 < _shuffleHistory.length) {
        _shuffleHistory.removeRange(
          _shuffleHistoryIndex + 1,
          _shuffleHistory.length,
        );
      }
      _shuffleHistory.add(song);
      _shuffleHistoryIndex = _shuffleHistory.length - 1;
    }
    notifyListeners();
    if (generation != _playGeneration || _disposed) return;
    final interruptedLoad = _interruptSourceLoad(
      stop: changedSong && previousSong != null,
    );
    if (changedSong) unawaited(loadLyrics());
    AudioSource? attemptedCachedSource;
    try {
      if (interruptedLoad != null) {
        await interruptedLoad;
        if (generation != _playGeneration || _disposed) return;
      }
      var address = song.url;
      Map? stream;
      String? streamScript;
      File? cacheFile;
      var headers = <String, String>{};
      final localTask = _localDownloads[_songKey(song)];
      File? localFile;
      if (localTask != null) {
        localFile = await downloads.fileFor(localTask);
        if (generation != _playGeneration || _disposed) return;
        if (localFile == null) {
          await downloads.verifyFile(localTask);
          throw const FormatException('本地文件不存在，请重新下载');
        }
        _currentQuality = localTask.quality;
      }
      if (localFile == null && address == null) {
        final source = sources
            .where((source) => source.id == song.sourceId)
            .firstOrNull;
        final ref = song.raw['ref'];
        if (source == null || ref is! Map || song.source.isEmpty) {
          throw const FormatException('找不到这首歌曲所属的音源，请重新搜索');
        }
        final dir = await getApplicationSupportDirectory();
        final script = await File('${dir.path}/sources/${source.id}.js')
            .readAsString();
        if (generation != _playGeneration || _disposed) return;
        final manifest = CeruManifest.parse(script);
        if (!manifest.providers.any(
          (p) => p.id == song.source && p.canResolve,
        )) {
          throw const FormatException('该平台不支持播放');
        }
        final provider = manifest.providers.firstWhere(
          (p) => p.id == song.source && p.canResolve,
        );
        _songQualities = _qualitiesForSong(song, provider);
        final preferred =
            requestedQuality ?? qualityForPlatform(source, provider);
        final quality = _initialSongQuality(
          preferred,
          provider,
          _songQualities,
        );
        if (_qualityAnchor == null &&
            preferred != null &&
            provider.qualities.contains(preferred) &&
            quality != null &&
            preferred != quality) {
          _unavailableQuality = preferred;
        }
        _qualityAnchor ??= quality;
        _currentQuality = quality;
        if (quality != null) _attemptedQualities.add(quality);
        notifyListeners();
        try {
          cacheFile = await audioCache.fileFor([
            song.sourceId,
            song.source,
            song.id,
            quality,
          ]);
        } catch (_) {
          // Playback remains available if the cache directory is unavailable.
        }
        if (generation != _playGeneration || _disposed) return;
        final cached = cacheFile != null && await cacheFile.exists();
        if (!cached || Platform.isWindows) {
          final result = await runtime.resolve(
            supportsStream: true,
            script: script,
            providerId: song.source,
            resource: Map<String, dynamic>.from(ref),
            quality: quality,
            cancellationToken: cancellation,
          );
          if (generation != _playGeneration || _disposed) return;
          if (!sources.any((item) => item.id == source.id)) {
            throw const FormatException('音源已被删除，请重新搜索');
          }
          if (result['ok'] != true) {
            final fault = result['error'];
            final code = fault is Map ? fault['code'] : null;
            throw CeruPluginException(switch (code) {
              'AUTH_REQUIRED' || 'ENTITLEMENT_EXPIRED' => '音源需要登录或播放权益已过期',
              'RATE_LIMITED' => '音源请求过于频繁，请稍后重试',
              'NOT_FOUND' || 'REGION_UNAVAILABLE' => '歌曲不存在或当前地区无法播放',
              'UNSUPPORTED' => '音源不支持播放这首歌曲',
              'PERMISSION_DENIED' => '音源没有播放所需的权限',
              _ => '获取播放地址失败，请检查音源或网络后重试',
            });
          }
          stream = result['stream'] as Map?;
          streamScript = script;
          address = result['url'] is String ? result['url'] as String : null;
          final rawHeaders = result['requestHeaders'];
          if (rawHeaders is Map) {
            for (final entry in rawHeaders.entries) {
              if (entry.key is! String ||
                  entry.value is! String ||
                  !RegExp(r"^[!#\$%&'*+.^_`|~0-9A-Za-z-]+$")
                      .hasMatch(entry.key as String) ||
                  (entry.value as String).contains(RegExp(r'[\r\n]'))) {
                throw const FormatException('音源返回了无效的播放请求头');
              }
              headers[entry.key as String] = entry.value as String;
            }
          }
        }
      } else {
        try {
          cacheFile = await audioCache.fileFor([
            song.sourceId,
            song.source,
            song.id,
            song.url,
          ]);
        } catch (_) {}
      }
      if (generation != _playGeneration || _disposed) return;
      final cached = cacheFile != null && await cacheFile.exists();
      final url = Uri.tryParse(address ?? '');
      if (localFile == null &&
          (!cached || Platform.isWindows) &&
          (url == null ||
              (url.scheme != 'https' && url.scheme != 'http') ||
              url.host.isEmpty ||
              url.userInfo.isNotEmpty)) {
        throw const FormatException('音源没有返回有效的 HTTP 或 HTTPS 播放地址');
      }
      if (generation != _playGeneration || _disposed) return;
      _loadingSourceGeneration = generation;
      try {
        final tag = MediaItem(
          id: song.id,
          title: song.title,
          artist: song.artist,
          album: song.album,
          artUri: song.cover == null ? null : Uri.tryParse(song.cover!),
        );
        final preciseTiming = _needsPreciseTiming(_currentQuality);
        final needsPreciseDarwinTiming =
            (Platform.isIOS || Platform.isMacOS) && preciseTiming;
        final AudioSource audioSource;
        if (localFile != null) {
          audioSource = Platform.isIOS || needsPreciseDarwinTiming
              ? _preciseDarwinSource(localFile.uri, tag: tag)
              : AudioSource.file(localFile.path, tag: tag);
        } else if (stream != null) {
          final server = await PluginStreamServer.start(
            runtime.playbackStream(stream, streamScript!, url!, headers),
          );
          if (generation != _playGeneration || _disposed) {
            server.close();
            return;
          }
          _pluginStreamServer = server;
          audioSource = needsPreciseDarwinTiming || Platform.isIOS
              ? _preciseDarwinSource(server.uri, tag: tag)
              : AudioSource.uri(server.uri, tag: tag);
        } else if (Platform.isWindows) {
          // just_audio 0.10.6 renames its .part cache before closing the write
          // stream. Windows rejects that rename, so stream directly instead.
          audioSource = AudioSource.uri(
            url!,
            headers: headers.isEmpty ? null : headers,
            tag: tag,
          );
        } else if (cacheFile != null) {
          final cacheUri = url ?? Uri.parse('https://cache.invalid/');
          if (Platform.isIOS || (Platform.isMacOS && preciseTiming)) {
            audioSource = await audioCache.isolatedSource(
              file: cacheFile,
              uri: cacheUri,
              headers: headers.isEmpty ? null : headers,
              tag: tag,
              preferPreciseTiming: preciseTiming,
            );
          } else {
            audioSource = await audioCache.source(
              file: cacheFile,
              uri: cacheUri,
              headers: headers.isEmpty ? null : headers,
              tag: tag,
            );
          }
          attemptedCachedSource = audioSource;
        } else if (needsPreciseDarwinTiming) {
          audioSource = _preciseDarwinSource(
            url!,
            headers: headers.isEmpty ? null : headers,
            tag: tag,
          );
        } else {
          audioSource = AudioSource.uri(
            url!,
            headers: headers.isEmpty ? null : headers,
            tag: tag,
          );
        }
        if (generation != _playGeneration || _disposed) return;
        final loadingPlayer = player;
        try {
          await loadingPlayer
              .setAudioSource(audioSource, initialPosition: position)
              .timeout(sourceLoadTimeout);
        } on TimeoutException {
          if (generation == _playGeneration && !_disposed) {
            await _interruptSourceLoad();
            if (generation == _playGeneration && !_disposed) {
              _replaceStalledPlayer(loadingPlayer);
            }
          }
          rethrow;
        }
      } finally {
        if (_loadingSourceGeneration == generation) {
          _loadingSourceGeneration = null;
        }
      }
      if (generation != _playGeneration || _disposed) return;
      _loadedCachedSource = attemptedCachedSource;
      final isDetached =
          _detachedCurrent &&
          (index < 0 || _detachedPlayGeneration == generation);
      final actualIndex = isDetached
          ? -1
          : queue.indexWhere((item) => sameSong(item, song));
      if (actualIndex < 0 && !isDetached) return;
      _detachedCurrent = isDetached;
      _detachedPlayGeneration = null;
      if (position == null || current == null || !sameSong(current!, song)) {
        _completedPlaybackCount = 0;
      }
      queueIndex = actualIndex;
      current = song;
      _restoredPlayback = false;
      _restoredPosition = position ?? Duration.zero;
      resolvingSong = null;
      unawaited(loadLyrics());
      notifyListeners();
      unawaited(_saveQueue());
      unawaited(_prefetchQueue());
      if (startPlaying) {
        unawaited(
          player.play().catchError((Object error, StackTrace stack) {
            DiagnosticLog.instance.record(
              '播放启动失败',
              error,
              stack: stack,
              context: _playbackLogContext(song),
            );
            unawaited(_handlePlayerFailure(generation));
          }),
        );
      }
      if (_unavailableQuality != null && _currentQuality != null) {
        // Let an immediate play failure start its next retry before reporting.
        final report = Future<void>.delayed(Duration.zero, () {
          if (_disposed || generation != _playGeneration) return;
          final unavailable = _unavailableQuality;
          final selected = _currentQuality;
          _unavailableQuality = null;
          if (unavailable != null &&
              selected != null &&
              unavailable != selected) {
            _setSongPlatformQuality(song, selected, onlyIf: unavailable);
            _qualitySwitches.add((
              unavailable: unavailable,
              selected: selected,
              source: song.source,
            ));
          }
        });
        // A player-error handler must finish before it can process a deferred
        // failure from the new source.
        if (_handlingPlayerError) {
          unawaited(report);
        } else {
          await report;
        }
      }
      unawaited(_recordRecentPlay(song).catchError((Object _) {}));
      if (startPlaying && position == null) {
        unawaited(_recordPlayCount(song).catchError((Object _) {}));
      }
    } catch (error, stack) {
      if (generation != _playGeneration || _disposed) return;
      if (error is! AudioCacheInvalidated && error is! CeruOperationCancelled) {
        DiagnosticLog.instance.record(
          '播放加载失败',
          error,
          stack: stack,
          context: _playbackLogContext(song),
        );
      }
      if (attemptedCachedSource != null) {
        audioCache.discard(attemptedCachedSource);
      }
      if (error is AudioCacheInvalidated) {
        await _playSong(
          song,
          index,
          position: position,
          requestedQuality: _currentQuality,
          startPlaying: startPlaying,
          preserveQualityAttempts: true,
        );
        return;
      }
      if (await _retryNextQuality(
        song,
        index,
        position: position,
        startPlaying: startPlaying,
      )) {
        return;
      }
      if (await _retryNextPlatform(
        song,
        index,
        position: position,
        startPlaying: startPlaying,
      )) {
        return;
      }
      if (generation != _playGeneration || _disposed) return;
      try {
        await _interruptSourceLoad(stop: true);
      } catch (_) {
        // Keep the failed song and its retry action even if stopping fails.
      }
      if (generation != _playGeneration || _disposed) return;
      final isDetached =
          _detachedCurrent &&
          (index < 0 || _detachedPlayGeneration == generation);
      final actualIndex = isDetached
          ? -1
          : queue.indexWhere((item) => sameSong(item, song));
      if (actualIndex < 0 && !isDetached) return;
      final changedSong = current == null || !sameSong(current!, song);
      _loadedCachedSource = null;
      _detachedCurrent = isDetached;
      _detachedPlayGeneration = null;
      current = song;
      queueIndex = actualIndex;
      failedQueueIndex = actualIndex;
      _restoredPlayback = true;
      _restoredPosition = position ?? Duration.zero;
      if (changedSong) _completedPlaybackCount = 0;
      resolvingSong = null;
      playbackError = error is FormatException
          ? error.message
          : '播放失败，请检查网络或重试';
      AppErrors.report(error, fallback: playbackError);
      if (changedSong) unawaited(loadLyrics());
      notifyListeners();
      unawaited(_saveQueue());
    } finally {
      if (identical(_playCancellation, cancellation)) {
        _playCancellation = null;
      }
    }
  }

  Future<void> retryPlayback() async {
    if (_detachedCurrent && current != null && failedQueueIndex < 0) {
      await _playSong(
        current!,
        -1,
        position: _restoredPlayback ? _restoredPosition : null,
      );
      return;
    }
    if (failedQueueIndex < 0 || failedQueueIndex >= queue.length) return;
    await playQueueIndex(
      failedQueueIndex,
      position: _restoredPlayback && failedQueueIndex == queueIndex
          ? _restoredPosition
          : null,
    );
  }

  Future<void> loadLyrics({bool forceRefresh = false}) async {
    final song = current;
    if (song == null) return;
    final generation = ++_lyricsGeneration;
    lyrics = [];
    lyricsError = null;
    lyricsLoading = true;
    notifyListeners();
    try {
      final localTask = _localDownloads[_songKey(song)];
      if (localTask != null) {
        final document = await downloads.lyricsFor(localTask);
        if (generation != _lyricsGeneration || _disposed) return;
        final parsed = document == null
            ? <LyricLine>[]
            : parseCeruLyrics(document);
        if (parsed.isEmpty) {
          lyricsError = '暂无歌词';
        } else {
          lyrics = parsed;
        }
        return;
      }
      final ref = song.raw['ref'];
      final source = sources
          .where((item) => item.id == song.sourceId)
          .firstOrNull;
      if (source == null || ref is! Map || song.source.isEmpty) {
        lyricsError = '暂无歌词';
        return;
      }
      final key = jsonEncode([source.id, ref]);
      final cached = _lyricsCache[key];
      if (!forceRefresh && cached != null) {
        lyrics = cached;
        return;
      }
      final dir = await getApplicationSupportDirectory();
      final script = await File('${dir.path}/sources/${source.id}.js')
          .readAsString();
      final manifest = CeruManifest.parse(script);
      if (!manifest.providers.any(
        (p) => p.id == song.source && p.canGetLyrics,
      )) {
        if (generation == _lyricsGeneration && !_disposed) {
          lyricsError = '该音源暂不支持歌词';
        }
        return;
      }
      final document = await runtime.lyrics(
        script: script,
        providerId: song.source,
        resource: Map<String, dynamic>.from(ref),
      );
      if (generation != _lyricsGeneration || _disposed) return;
      if (!sources.any((item) => item.id == source.id)) {
        lyricsError = '音源已删除';
        return;
      }
      final parsed = parseCeruLyrics(document);
      if (parsed.isEmpty) {
        lyricsError = '暂无歌词';
      } else {
        lyrics = parsed;
        _lyricsCache[key] = parsed;
      }
    } catch (failure) {
      if (generation == _lyricsGeneration && !_disposed) {
        lyricsError = failure is CeruPluginException ? '' : '获取歌词失败，请重试';
        AppErrors.report(failure, fallback: '获取歌词失败，请重试');
      }
    } finally {
      if (generation == _lyricsGeneration && !_disposed) {
        lyricsLoading = false;
        notifyListeners();
      }
    }
  }

  void setSleepTimer(Duration duration) {
    if (duration <= Duration.zero) {
      throw ArgumentError.value(duration, 'duration');
    }
    _sleepTimer?.cancel();
    sleepTimerEnd = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepTimer = null;
      sleepTimerEnd = null;
      _playGeneration++;
      _cancelPlayRequest();
      resolvingSong = null;
      _waitingForNext = false;
      _pendingRemovedIndex = null;
      notifyListeners();
      try {
        await player.pause();
        await _saveQueue();
      } catch (_) {
        if (!_disposed) {
          playbackError = '定时暂停失败，请重试';
          notifyListeners();
        }
      }
    });
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepTimerEnd = null;
    notifyListeners();
  }

  Future<void> togglePlayback() async {
    if (_restoredPlayback && _detachedCurrent && current != null) {
      await _playSong(current!, -1, position: _restoredPosition);
      return;
    }
    if (_restoredPlayback && queueIndex >= 0) {
      await playQueueIndex(queueIndex, position: _restoredPosition);
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
      if (current != null) {
        unawaited(_recordPlayCount(current!).catchError((Object _) {}));
      }
      _qualityStartPlaying = true;
      final generation = _playGeneration;
      unawaited(
        player.play().catchError((Object _) {
          unawaited(_handlePlayerFailure(generation));
        }),
      );
    } else if (player.playing) {
      _qualityStartPlaying = false;
      await player.pause();
      await _saveQueue();
    } else {
      _qualityStartPlaying = true;
      final generation = _playGeneration;
      unawaited(
        player.play().catchError((Object _) {
          unawaited(_handlePlayerFailure(generation));
        }),
      );
    }
  }

  @override
  void dispose() {
    if (_positionSaveTimer != null) unawaited(_saveQueue());
    _disposed = true;
    downloads.removeListener(_downloadsChanged);
    downloads.dispose();
    _searchGeneration++;
    _playGeneration++;
    _cancelPlayRequest();
    _queueGeneration++;
    _positionSaveTimer?.cancel();
    _sleepTimer?.cancel();
    _positionSubscription?.cancel();
    _processingSubscription?.cancel();
    _errorSubscription?.cancel();
    _qualitySwitches.close();
    player.dispose();
    audioCache.dispose();
    super.dispose();
  }
}
