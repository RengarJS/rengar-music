import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:amlv/amlv.dart' show LyricLine;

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
  });
  final String id, name, version, author;
  final String pluginId;
  final List<String> providers;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'author': author,
    'pluginId': pluginId,
    'providers': providers,
  };
  factory MusicSource.fromJson(Map<String, dynamic> json) => MusicSource(
    id: json['id'] as String,
    name: json['name'] as String,
    version: json['version'] as String,
    author: json['author'] as String,
    pluginId: json['pluginId'] as String? ?? '',
    providers: (json['providers'] as List? ?? []).whereType<String>().toList(),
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
          : null;
  final Map<String, dynamic> ref;
  final String sourceId, title, subtitle;
  final String? artwork;

  Map<String, dynamic> toJson() => {
    'ref': ref,
    'title': title,
    'subtitle': subtitle,
    'playlist': {'artworkUrl': artwork},
    'sourceId': sourceId,
  };
}

enum PlaybackMode { sequential, repeatAll, repeatOne, shuffle, repeatCount }

class MusicController extends ChangeNotifier {
  MusicController({AudioPlayer? player, CeruRuntime? runtime})
    : player = player ?? AudioPlayer(useProxyForRequestHeaders: false),
      runtime = runtime ?? CeruRuntime();
  final AudioPlayer player;
  final CeruRuntime runtime;
  SharedPreferences? _prefs;
  List<MusicSource> sources = [];
  static const selectedSourcePreferenceKey = 'selected_source_id';
  String? _selectedSourceId;
  int _providerLoadGeneration = 0;
  Future<void> _sourceSelectionWrites = Future.value();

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
  Future<void> _libraryWrites = Future.value();
  List<String> _searchHistory = [];
  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  Future<void>? _historyLoading;
  Future<void> _historyWrites = Future.value();
  List<Song> _recentPlays = [];
  List<Song> get recentPlays => List.unmodifiable(_recentPlays);
  Future<void>? _recentPlaysLoading;
  Future<void> _recentPlaysWrites = Future.value();
  bool _recentPlaysReadable = true;

  Future<void> loadRecentPlays() => _recentPlaysLoading ??= () async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('recent_plays');
    if (stored != null) {
      try {
        final data = jsonDecode(stored) as Map<String, dynamic>;
        if (data['version'] != 1) throw const FormatException();
        _recentPlays = _uniqueSongs(
          LocalPlaylist.fromJson({
            'id': 'recent',
            'name': '',
            'songs': data['songs'],
          }).songs,
        ).take(100).toList();
      } catch (_) {
        _recentPlaysReadable = false;
      }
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
    final snapshot = jsonEncode({
      'version': 1,
      'songs': LocalPlaylist(
        id: 'recent',
        name: '',
        songs: _recentPlays,
      ).toJson()['songs'],
    });
    _recentPlaysWrites = _recentPlaysWrites.catchError((Object _) {}).then((
      _,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('recent_plays', snapshot);
    });
    await _recentPlaysWrites;
  }

  Future<void> loadSearchHistory() => _historyLoading ??= () async {
    final prefs = await SharedPreferences.getInstance();
    _searchHistory = prefs.getStringList('search_history') ?? [];
    if (!_disposed) notifyListeners();
  }();

  Future<void> _saveSearchHistory() {
    final snapshot = List<String>.of(_searchHistory);
    _historyWrites = _historyWrites.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('search_history', snapshot);
    });
    return _historyWrites;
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
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('local_library');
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
    final snapshot = encodeLocalLibrary(_localPlaylists);
    _libraryWrites = _libraryWrites.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('local_library', snapshot)) {
        throw StateError('保存歌单失败');
      }
    });
    return _libraryWrites;
  }

  Future<void> createLocalPlaylist(String name, {Song? initialSong}) async {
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
  List<PlaylistEntry> playlistResults = [];
  List<Song> queue = [];
  List<CeruProvider> searchProviders = [];
  List<CeruProvider> recommendationProviders = [];
  String? selectedProvider;
  String? error;
  bool searching = false;
  bool playlistSearching = false;
  bool hasSearched = false;
  bool _disposed = false;
  Song? current;
  List<LyricLine> lyrics = [];
  bool lyricsLoading = false;
  String? lyricsError;
  int _lyricsGeneration = 0;
  final Map<String, List<LyricLine>> _lyricsCache = {};
  int _searchGeneration = 0;
  int _playGeneration = 0;
  int queueIndex = -1;
  int failedQueueIndex = -1;
  Song? resolvingSong;
  String? playbackError;
  StreamSubscription<ProcessingState>? _processingSubscription;
  StreamSubscription<PlayerException>? _errorSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  PlaybackMode playbackMode = PlaybackMode.sequential;
  int playbackCount = 2;
  int _completedPlaybackCount = 0;
  PlaylistEntry? _queuePlaylist;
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
  int? _pendingRemovedIndex;
  Duration _restoredPosition = Duration.zero;
  Timer? _positionSaveTimer;
  Timer? _sleepTimer;
  DateTime? sleepTimerEnd;
  Future<void> _queueWrites = Future.value();

  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    await _loadLocalLibrary();
    if (_disposed) return;
    await loadRecentPlays();
    if (_disposed) return;
    try {
      sources = (_prefs!.getStringList('sources') ?? [])
          .map(
            (value) =>
                MusicSource.fromJson(jsonDecode(value) as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      sources = [];
    }
    _selectedSourceId = _prefs!.getString(selectedSourcePreferenceKey);
    await _loadProviders();
    if (_disposed) return;
    _restoreQueue();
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
    _errorSubscription = player.errorStream.listen((_) {
      if (!_disposed) {
        failedQueueIndex = queueIndex;
        playbackError = '播放失败，请检查网络或重试';
        notifyListeners();
      }
    });
    notifyListeners();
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
      selectedProvider =
          searchProviders
              .where((provider) => provider.id == 'kg')
              .firstOrNull
              ?.id ??
          searchProviders.firstOrNull?.id;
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

  Future<List<Map<String, dynamic>>> recommendationCategories(
    String providerId,
  ) async {
    final (source, script) = await _recommendationSource();
    final result = await runtime.playlistCategories(
      script: script,
      providerId: providerId,
    );
    if (!sources.any((s) => s.id == source.id)) {
      throw const FormatException('音源已删除');
    }
    return _ceruItems(result);
  }

  Future<(List<PlaylistEntry>, String?)> recommendationPlaylists(
    String providerId,
    Map<String, dynamic> ref, {
    String? cursor,
  }) async {
    final (source, script) = await _recommendationSource();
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
  }

  List<Map<String, dynamic>> _ceruItems(Map<String, dynamic> result) {
    if (result['items'] is! List) throw const FormatException('插件返回的数据无效');
    return (result['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  void selectProvider(String id) {
    if (!searchProviders.any((provider) => provider.id == id)) return;
    selectedProvider = id;
    _searchGeneration++;
    results = [];
    playlistResults = [];
    searching = false;
    playlistSearching = false;
    error = null;
    hasSearched = false;
    notifyListeners();
  }

  void _clearSearch() {
    _searchGeneration++;
    results = [];
    playlistResults = [];
    searching = false;
    playlistSearching = false;
    error = null;
    hasSearched = false;
  }

  Future<void> _saveSelectedSource() {
    final id = _selectedSourceId;
    _sourceSelectionWrites = _sourceSelectionWrites.then((_) async {
      if (id == null) {
        await _prefs?.remove(selectedSourcePreferenceKey);
      } else {
        await _prefs?.setString(selectedSourcePreferenceKey, id);
      }
    });
    return _sourceSelectionWrites;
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
    hasSearched = true;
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
        final data = await runtime.search(
          script: script,
          providerId: provider.id,
          query: query,
        );
        if (generation == _searchGeneration && !_disposed) {
          results = data
              .map((item) => Song.fromCeru(item, sourceId: source.id))
              .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
              .toList();
        }
      } catch (_) {
        if (generation == _searchGeneration && !_disposed) {
          error = '插件搜索失败，请检查网络后重试';
        }
      } finally {
        if (generation == _searchGeneration && !_disposed) {
          searching = false;
          notifyListeners();
        }
      }
      await playlistFuture;
    } catch (_) {
      if (generation == _searchGeneration) {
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

  Future<void> importSource({
    required Future<bool> Function(CeruManifest manifest) confirm,
  }) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['js'],
    );
    if (file == null) return;
    final size = await file.length();
    const maxSize = 4 * 1024 * 1024;
    if (size != null && size > maxSize) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > maxSize) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    final script = utf8.decode(bytes);
    final manifest = CeruManifest.parse(script);
    if (sources.any((source) => source.pluginId == manifest.id)) {
      throw const FormatException('该插件已导入，请先删除旧版本');
    }
    if (!await confirm(manifest) || _disposed) return;
    if (sources.any((source) => source.pluginId == manifest.id)) {
      throw const FormatException('该插件已导入，请先删除旧版本');
    }
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/sources',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$id.js').writeAsBytes(bytes, flush: true);
    final hadSource = selectedSource != null;
    sources = [
      ...sources,
      MusicSource(
        id: id,
        name: manifest.name,
        version: manifest.version,
        author: manifest.author,
        pluginId: manifest.id,
        providers: manifest.providers
            .where((provider) => provider.canSearch)
            .map((provider) => provider.name)
            .toList(),
      ),
    ];
    await _saveSources();
    if (!hadSource) {
      _selectedSourceId = id;
      await _saveSelectedSource();
      await _loadProviders();
    }
    notifyListeners();
  }

  Future<void> removeSource(MusicSource source) async {
    final wasSelected = selectedSource?.id == source.id;
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/sources/${source.id}.js');
    if (await file.exists()) await file.delete();
    sources = sources.where((item) => item.id != source.id).toList();
    await _saveSources();
    if (wasSelected) {
      _selectedSourceId = selectedSource?.id;
      _clearSearch();
      final loading = _loadProviders();
      notifyListeners();
      await Future.wait([_saveSelectedSource(), loading]);
    }
    notifyListeners();
  }

  Future<void> _saveSources() async => _prefs?.setStringList(
    'sources',
    sources.map((s) => jsonEncode(s.toJson())).toList(),
  );

  List<Song> _uniqueSongs(Iterable<Song> songs) {
    final result = <Song>[];
    final seen = <(String, String, String?)>{};
    for (final song in songs) {
      if (seen.add((song.id, song.source, song.sourceId))) result.add(song);
    }
    return result;
  }

  void _restoreQueue() {
    final stored = _prefs?.getString('playback_queue');
    if (stored == null) return;
    try {
      final data = jsonDecode(stored) as Map<String, dynamic>;
      if (data['version'] != 1) return;
      queue = _uniqueSongs(
        LocalPlaylist.fromJson({
          'id': 'queue',
          'name': '',
          'songs': data['songs'],
        }).songs,
      );
      final index = data['index'] as int? ?? -1;
      queueIndex = index >= 0 && index < queue.length ? index : -1;
      current = queueIndex < 0 ? null : queue[queueIndex];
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
    final prefs = _prefs;
    if (prefs == null) return Future.value();
    final snapshot = jsonEncode({
      'version': 1,
      'songs': LocalPlaylist(
        id: 'queue',
        name: '',
        songs: queue,
      ).toJson()['songs'],
      'index': queueIndex,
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
    });
    _queueWrites = _queueWrites.catchError((Object _) {}).then((_) async {
      if (!await prefs.setString('playback_queue', snapshot)) {
        throw StateError('保存播放列表失败');
      }
    });
    return _queueWrites.catchError((Object _) {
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
  }) async {
    final list = _uniqueSongs(
      songs != null && songs.any((item) => sameSong(item, song))
          ? songs
          : [song],
    );
    final generation = ++_queueGeneration;
    ++_playGeneration;
    _queuePageRequest = null;
    _waitingForNext = false;
    _pendingRemovedIndex = null;
    queueLoading = false;
    queueLoadError = null;
    _removedRemoteSongs.clear();
    _queuePlaylist = playlist;
    queueCursor = playlist == null ? null : cursor;
    queue = list;
    queueIndex = -1;
    current = null;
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
    notifyListeners();
    await player.stop();
    if (_disposed || generation != _queueGeneration) return;
    final index = list.indexWhere((item) => sameSong(item, song));
    await playQueueIndex(index);
  }

  int addToQueue(Song song, {bool next = false}) {
    var index = queue.indexWhere((item) => sameSong(item, song));
    if (index >= 0 && (!next || index == queueIndex)) return index;
    final failedSong = failedQueueIndex >= 0 && failedQueueIndex < queue.length
        ? queue[failedQueueIndex]
        : null;
    final updated = List<Song>.of(queue);
    if (index >= 0) {
      updated.removeAt(index);
      if (index < queueIndex) queueIndex--;
    }
    index = next && queueIndex >= 0 ? queueIndex + 1 : updated.length;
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

  Future<void> clearQueue() async {
    ++_queueGeneration;
    ++_playGeneration;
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
        final additions = songs.where(
          (song) => !_removedRemoteSongs.any((item) => sameSong(item, song)),
        );
        queue = _uniqueSongs([...queue, ...additions]);
        queueCursor = next;
        await _saveQueue();
      } catch (_) {
        if (!_disposed && generation == _queueGeneration) {
          queueLoadError = '加载更多歌曲失败，请重试';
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

  Future<void> nextTrack({bool automatic = false}) async {
    if (queueIndex < 0 || resolvingSong != null) return;
    if (automatic &&
        playbackMode == PlaybackMode.repeatCount &&
        _completedPlaybackCount + 1 < playbackCount) {
      _completedPlaybackCount++;
      await player.seek(Duration.zero);
      unawaited(_saveQueue());
      unawaited(player.play());
      return;
    }
    if (automatic && playbackMode == PlaybackMode.repeatOne) {
      await player.seek(Duration.zero);
      unawaited(player.play());
      return;
    }
    if (queueIndex >= queue.length - 1 && queueCursor != null) {
      if (automatic) _waitingForNext = true;
      if (queueLoadError != null) return;
      final generation = _queueGeneration;
      final playGeneration = _playGeneration;
      await retryQueueLoading();
      if (_disposed ||
          generation != _queueGeneration ||
          playGeneration != _playGeneration ||
          queueLoadError != null) {
        return;
      }
      if (queueIndex >= queue.length - 1 && queueCursor != null) {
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
        if (next >= queueIndex) next++;
      }
    } else {
      next = queueIndex + 1;
      if (next >= queue.length && playbackMode == PlaybackMode.repeatAll) {
        next = 0;
      }
    }
    if (next >= 0 && next < queue.length) await playQueueIndex(next);
  }

  Future<void> previousTrack() async {
    if (queueIndex < 0 || resolvingSong != null) return;
    if (playbackMode == PlaybackMode.shuffle) {
      if (_shuffleHistoryIndex <= 0) return;
      final previous = _shuffleHistory[--_shuffleHistoryIndex];
      final index = queue.indexWhere((song) => sameSong(song, previous));
      if (index >= 0) await playQueueIndex(index);
      return;
    }
    final index = queueIndex > 0
        ? queueIndex - 1
        : (playbackMode == PlaybackMode.repeatAll ? queue.length - 1 : -1);
    if (index >= 0) await playQueueIndex(index);
  }

  Future<void> playQueueIndex(int index, {Duration? position}) async {
    if (index < 0 || index >= queue.length) return;
    _pendingRemovedIndex = null;
    _waitingForNext = false;
    final song = queue[index];
    final generation = ++_playGeneration;
    failedQueueIndex = index;
    resolvingSong = song;
    playbackError = null;
    notifyListeners();
    try {
      var address = song.url;
      var headers = <String, String>{};
      if (address == null) {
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
        final manifest = CeruManifest.parse(script);
        if (!manifest.providers.any(
          (p) => p.id == song.source && p.canResolve,
        )) {
          throw const FormatException('该平台不支持播放');
        }
        final result = await runtime.resolve(
          script: script,
          providerId: song.source,
          resource: Map<String, dynamic>.from(ref),
        );
        if (generation != _playGeneration || _disposed) return;
        if (!sources.any((item) => item.id == source.id)) {
          throw const FormatException('音源已被删除，请重新搜索');
        }
        if (result['ok'] != true) {
          final fault = result['error'];
          final code = fault is Map ? fault['code'] : null;
          throw FormatException(switch (code) {
            'AUTH_REQUIRED' || 'ENTITLEMENT_EXPIRED' => '音源需要登录或播放权益已过期',
            'RATE_LIMITED' => '音源请求过于频繁，请稍后重试',
            'NOT_FOUND' || 'REGION_UNAVAILABLE' => '歌曲不存在或当前地区无法播放',
            'UNSUPPORTED' => '音源不支持播放这首歌曲',
            'PERMISSION_DENIED' => '音源没有播放所需的权限',
            _ => '获取播放地址失败，请检查音源或网络后重试',
          });
        }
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
      final url = Uri.tryParse(address ?? '');
      if (url == null ||
          (url.scheme != 'https' && url.scheme != 'http') ||
          url.host.isEmpty ||
          url.userInfo.isNotEmpty) {
        throw const FormatException('音源没有返回有效的 HTTP 或 HTTPS 播放地址');
      }
      if (generation != _playGeneration || _disposed) return;
      await player.setAudioSource(
        AudioSource.uri(
          url,
          headers: headers.isEmpty ? null : headers,
          tag: MediaItem(
            id: song.id,
            title: song.title,
            artist: song.artist,
            album: song.album,
            artUri: song.cover == null ? null : Uri.tryParse(song.cover!),
          ),
        ),
        initialPosition: position,
      );
      if (generation != _playGeneration || _disposed) return;
      final actualIndex = queue.indexWhere((item) => sameSong(item, song));
      if (actualIndex < 0) return;
      if (position == null || current == null || !sameSong(current!, song)) {
        _completedPlaybackCount = 0;
      }
      queueIndex = actualIndex;
      current = song;
      _restoredPlayback = false;
      _restoredPosition = position ?? Duration.zero;
      resolvingSong = null;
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
      unawaited(loadLyrics());
      notifyListeners();
      unawaited(_saveQueue());
      unawaited(_prefetchQueue());
      unawaited(
        player.play().catchError((Object _) {
          if (generation == _playGeneration && !_disposed) {
            playbackError = '播放失败，请检查网络或重试';
            notifyListeners();
          }
        }),
      );
      unawaited(_recordRecentPlay(song).catchError((Object _) {}));
    } catch (error) {
      if (generation != _playGeneration || _disposed) return;
      resolvingSong = null;
      playbackError = error is FormatException
          ? error.message
          : '播放失败，请检查网络或重试';
      notifyListeners();
      unawaited(_saveQueue());
    }
  }

  Future<void> retryPlayback() async {
    if (failedQueueIndex < 0 || failedQueueIndex >= queue.length) return;
    await playQueueIndex(
      failedQueueIndex,
      position: _restoredPlayback && failedQueueIndex == queueIndex
          ? _restoredPosition
          : null,
    );
  }

  Future<void> loadLyrics() async {
    final song = current;
    if (song == null) return;
    final generation = ++_lyricsGeneration;
    lyrics = [];
    lyricsError = null;
    lyricsLoading = true;
    notifyListeners();
    try {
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
      if (cached != null) {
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
    } catch (_) {
      if (generation == _lyricsGeneration && !_disposed) {
        lyricsError = '获取歌词失败，请重试';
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
    if (_restoredPlayback && queueIndex >= 0) {
      await playQueueIndex(queueIndex, position: _restoredPosition);
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
      unawaited(
        player.play().catchError((Object _) {
          if (!_disposed) {
            failedQueueIndex = queueIndex;
            playbackError = '播放失败，请检查网络或重试';
            notifyListeners();
          }
        }),
      );
    } else if (player.playing) {
      await player.pause();
      await _saveQueue();
    } else {
      unawaited(
        player.play().catchError((Object _) {
          if (!_disposed) {
            playbackError = '播放失败，请检查网络或重试';
            notifyListeners();
          }
        }),
      );
    }
  }

  @override
  void dispose() {
    if (_positionSaveTimer != null) unawaited(_saveQueue());
    _disposed = true;
    _searchGeneration++;
    _playGeneration++;
    _queueGeneration++;
    _positionSaveTimer?.cancel();
    _sleepTimer?.cancel();
    _positionSubscription?.cancel();
    _processingSubscription?.cancel();
    _errorSubscription?.cancel();
    player.dispose();
    super.dispose();
  }
}
