import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/diagnostic_log.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/ios_playback_task.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/local_audio.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/portal_music_api.dart';
import 'package:rengar_music/core/source_download.dart';
import 'package:rengar_music/core/apple_audio_stream.dart';
import 'package:rengar_music/core/plugin_stream.dart';

import 'package:amlv/amlv.dart' show LyricLine;

import 'request_retry.dart';

export 'package:rengar_music/core/music_models.dart';

part 'plugin_routing.dart';
part 'catalog_plugin.dart';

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

class _ForeignSongMatchException extends FormatException {
  const _ForeignSongMatchException(super.message);
}

class MusicController extends ChangeNotifier {
  MusicController({
    AudioPlayer? player,
    PluginRuntime? runtime,
    MusicStorage? storage,
    this.catalogStore = const CatalogStore(),
    PortalMusicApi? portalApi,
    AudioCache? audioCache,
    DownloadManager? downloadManager,
    AudioPlayer Function()? recoveryPlayerFactory,
    this.sourceLoadTimeout = const Duration(seconds: 20),
    this.sourceStopTimeout = const Duration(seconds: 2),
  }) : audioCache = audioCache ?? AudioCache(),
       _player = player ?? _createPlayer(),
       _recoveryPlayerFactory =
           recoveryPlayerFactory ?? (player == null ? _createPlayer : null),
       runtime = runtime ?? PluginRuntime(),
       storage = storage ?? MusicStorage(),
       portalApi = portalApi ?? PortalMusicApi() {
    downloads =
        downloadManager ??
        DownloadManager(
          storage: this.storage,
          resolve: _resolveDownload,
          resolveLyrics: _resolveDownloadLyrics,
        );
    downloads.addListener(_downloadsChanged);
    Portal.session.addListener(_onPortalSessionChanged);
    if (Portal.session.value != null) {
      _syncedSessionToken = Portal.session.value!.token;
    }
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
  final PluginRuntime runtime;
  final MusicStorage storage;
  final PortalMusicApi portalApi;
  static const _recommendationCacheDuration = Duration(minutes: 5);
  final Map<String, _RecommendationCacheEntry> _recommendationCache = {};
  final Map<(String, PluginCancellationToken?), Future<Object>>
  _recommendationRequests = {};
  int _recommendationCacheGeneration = 0;
  int _sourceRevision = 0;
  int get sourceRevision => _sourceRevision;
  late final DownloadManager downloads;

  void _downloadsChanged() {
    if (!_disposed) notifyListeners();
  }

  // Old QQ queue entries encoded both the song ID and its identifiers in the
  // ID string. The LX adapter expects a plain songmid and separate fields.
  // Other plugins own their opaque IDs, so leave them untouched.
  ({String id, Map<String, String> identifiers}) _resolveInputsFor(
    Song song,
    MusicSource source,
  ) {
    final original = (id: song.id, identifiers: song.identifiers);
    if (source.adapterId != 'rengar.lx.adapter' ||
        song.source != 'tx' ||
        song.id.length > 4096 ||
        !song.id.trimLeft().startsWith('[')) {
      return original;
    }
    try {
      final value = jsonDecode(song.id);
      if (value is! List ||
          value.length != 2 ||
          value[0] is! String ||
          value[1] is! Map<String, dynamic>) {
        return original;
      }
      final id = value[0] as String;
      if (!RegExp(r'^[a-zA-Z0-9]{1,80}$').hasMatch(id)) return original;
      final fields = value[1] as Map<String, dynamic>;
      if (fields.length > 16 ||
          fields.keys.any(
            (key) => !const {
              'songmid',
              'songMid',
              'songId',
              'mediaMid',
            }.contains(key),
          ) ||
          fields.values.any((value) => value is! String || value.isEmpty)) {
        return original;
      }
      final legacyMid = fields['songmid'] ?? fields['songMid'];
      if (legacyMid != id ||
          (fields['songmid'] != null && fields['songmid'] != id) ||
          (fields['songMid'] != null && fields['songMid'] != id) ||
          (song.identifiers['songmid'] != null &&
              song.identifiers['songmid'] != id) ||
          (song.identifiers['songMid'] != null &&
              song.identifiers['songMid'] != id)) {
        return original;
      }
      return (
        id: id,
        identifiers: {...fields.cast<String, String>(), ...song.identifiers},
      );
    } on FormatException {
      return original;
    }
  }

  Future<DownloadAddress> _resolveDownload(
    Song song,
    String? quality,
    PluginCancellationToken cancellation,
  ) async {
    if (song.url != null) return DownloadAddress(song.url!);
    final source = _resolvedPlaybackSourceFor(song);
    if (source == null || song.id.isEmpty || song.source.isEmpty) {
      throw const FormatException('下载插件未配置');
    }
    final script = await _pluginScript(source.id);
    final provider = _platform(source, song.source);
    if (provider == null || !provider.canResolve) {
      throw const FormatException('该平台不支持下载');
    }
    if (_requiresQualityMatch(song, provider) &&
        !_qualitiesForSong(song, source, provider).contains(quality)) {
      throw const FormatException('该音源不支持此歌曲的下载音质');
    }
    final inputs = _resolveInputsFor(song, source);
    final result = await runtime.resolve(
      script: script,
      providerId: song.source,
      id: inputs.id,
      identifiers: inputs.identifiers,
      quality: quality,
      cancellationToken: cancellation,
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
    final url = result['url'] as String;
    final stream = result['stream'] as Map<String, dynamic>?;
    if (stream != null) {
      final server = await _openPluginStream(
        script,
        song.source,
        Uri.parse(url),
        headers,
        stream,
        cancellationToken: cancellation,
      );
      return DownloadAddress(server.uri.toString(), const {}, server.close);
    }
    return DownloadAddress(url, headers);
  }

  Future<PluginStreamServer> _openPluginStream(
    String script,
    String provider,
    Uri url,
    Map<String, String> headers,
    Map<String, dynamic> stream, {
    PluginCancellationToken? cancellationToken,
  }) async {
    if (stream['type'] == 'apple-hls') {
      final apple = await AppleAudioStream.open(
        url: url.toString(),
        adamId: stream['adamId'] as String,
        keyUrl: stream['keyUrl'] as String,
        codec: stream['codec'] as String?,
        keyHeaders: headers,
        cancellationToken: cancellationToken,
      );
      return PluginStreamServer.start(apple);
    }
    final transformer = runtime.openAudioTransform(
      script: script,
      providerId: provider,
      info: stream['info'] as Map<String, dynamic>,
    );
    return PluginStreamServer.start(
      PluginStream(
        uri: url,
        headers: headers,
        length: stream['contentLength'] as int,
        contentType: stream['contentType'] as String,
        transform: transformer.transform,
        onClose: transformer.close,
      ),
    );
  }

  Future<Map<String, dynamic>?> _resolveDownloadLyrics(Song song) async {
    if (song.id.isEmpty || song.source.isEmpty) return null;
    final source = _resolvedPlaybackSourceFor(song);
    return _songLyrics(song, source);
  }

  Future<Map<String, dynamic>?> _songLyrics(
    Song song,
    MusicSource? source, {
    String? localScript,
    bool silent = false,
  }) async {
    final candidates = [
      ?source,
      ?_catalog?.source,
    ].where((s) => _platform(s, song.source)?.canGetLyrics == true).toList();
    Future<Map<String, dynamic>> read(MusicSource origin, bool quiet) async {
      final script =
          (origin == source ? localScript : null) ??
          await _pluginScript(origin.id);
      return runtime.lyrics(
        script: script,
        providerId: song.source,
        id: song.id,
        identifiers: song.identifiers,
        silent: quiet,
      );
    }

    for (final origin in candidates) {
      if (dataSource(origin.id) != origin) continue;
      final last = origin == candidates.last;
      try {
        final result = await read(origin, silent || !last);
        if (dataSource(origin.id) == origin &&
            (last || parsePluginLyrics(result).isNotEmpty)) {
          return result;
        }
      } catch (error) {
        if (last || error is PluginOperationCancelled) rethrow;
      }
    }
    return null;
  }

  final CatalogStore catalogStore;
  CatalogPlugin? _catalog;
  Future<void>? _catalogRequest;
  bool _catalogStarted = false;

  bool get needsCatalog =>
      _catalog == null &&
      selectedSource?.platforms.every(_hasCatalogFeatures) != true;

  bool get loadingCatalog => needsCatalog && _catalogRequest != null;

  Future<void> ensureCatalog() {
    if (_disposed || !_catalogStarted || !needsCatalog) {
      return Future.value();
    }
    return _startCatalogRequest();
  }

  Future<void> _startCatalogRequest() {
    final pending = _catalogRequest;
    if (pending != null) return pending;
    final request = _refreshCatalog().whenComplete(() {
      _catalogRequest = null;
      if (!_disposed && needsCatalog) notifyListeners();
    });
    _catalogRequest = request;
    if (needsCatalog) notifyListeners();
    return request;
  }

  Future<void> _requirePlaybackCatalog(PluginManifest manifest) async {
    if (manifest.isAdapter || manifest.providers.every(_hasCatalogFeatures)) {
      return;
    }
    // The incoming plugin may need data even when the current one is complete.
    if (_catalog == null && !_disposed) await _startCatalogRequest();
    if (_catalog == null) {
      throw const FormatException('平台数据加载失败，无法导入播放插件。请导入完整功能插件，或稍后重试。');
    }
  }

  Future<void> _refreshCatalog() async {
    try {
      final next = await catalogStore.update(_catalog);
      if (next == null || _disposed) return;
      _catalog = next;
      if (selectedSource?.platforms.every(_hasCatalogFeatures) == true) {
        // Keep the user's current search and page intact on independent plugins.
        _lyricsCache.clear();
        _rebindCloudSources();
        if (!_disposed) notifyListeners();
      } else {
        await _dataChanged();
      }
    } catch (error, stack) {
      DiagnosticLog.instance.record('平台数据更新失败', error, stack: stack);
    }
  }

  bool _storageInitialized = false;
  List<MusicSource> sources = [];
  final _disabledSources = <String>{};
  bool pluginEnabled(MusicSource source) =>
      !_disabledSources.contains(source.id);
  Iterable<MusicSource> get enabledSources =>
      sources.where((s) => !s.isAdapter && pluginEnabled(s));

  MusicSource? _adapter(String? id) =>
      sources.where((s) => s.isAdapter && s.pluginId == id).firstOrNull;

  void _checkAdapterUse(MusicSource source) {
    if (!source.isAdapter) return;
    for (final item in sources) {
      if (item.adapterId == source.pluginId) {
        throw FormatException('请先删除依赖此适配器的「${item.name}」');
      }
    }
  }

  Future<String> _pluginScript(String id) async {
    if (id == CatalogPlugin.id) {
      final catalog = _catalog;
      if (catalog == null) throw const FormatException('平台数据尚未就绪');
      return catalog.script;
    }
    final dir = await getApplicationSupportDirectory();
    final raw = await File('${dir.path}/plugins/$id.js').readAsString();
    final adapterId = sources.where((s) => s.id == id).firstOrNull?.adapterId;
    return adapterId == null ? raw : _bindAdapter(adapterId, raw);
  }

  Future<String> _bindAdapter(String id, String raw) async {
    final adapter = _adapter(id);
    if (adapter == null) throw FormatException('请先导入适配器 $id');
    final dir = await getApplicationSupportDirectory();
    final script = await File('${dir.path}/plugins/${adapter.id}.js')
        .readAsString();
    return PluginEngine.bind(script, raw);
  }

  void _activateOnly(MusicSource source) {
    for (final other in sources) {
      if (!other.isAdapter && other.id != source.id) {
        _disabledSources.add(other.id);
      }
    }
    _disabledSources.remove(source.id);
    _selectedSourceId = source.id;
  }

  Future<void> enableSource(MusicSource source, bool enabled) async {
    if (!sources.contains(source)) throw const FormatException('插件已变更，请重试');
    if (source.isAdapter || enabled == pluginEnabled(source)) return;
    if (enabled) {
      final error = activationError(source);
      if (error != null) throw FormatException(error);
      _activateOnly(source);
    } else {
      _disabledSources.add(source.id);
      _selectedSourceId = null;
    }
    await Future.wait([_dataChanged(), _saveSources(), _saveSelectedSource()]);
  }

  static const selectedSourcePreferenceKey = 'selected_source_id';
  String? _selectedSourceId;
  Map<String, Map<String, String>> _platformQualities = {};
  Map<String, String> _selectedProviders = {};

  String? qualityForPlatform(MusicSource source, PluginProvider provider) {
    if (!provider.canResolve ||
        provider.qualities.isEmpty ||
        provider.qualities.any(
          (quality) => !provider.qualityNames.containsKey(quality),
        )) {
      return null;
    }
    final selected = _platformQualities[source.id]?[provider.id];
    if (provider.qualities.contains(selected)) return selected;
    return provider.qualities[provider.qualities.length > 1 ? 1 : 0];
  }

  String qualityName(Song song, String? quality) {
    final source = _resolvedPlaybackSourceFor(song);
    final provider = source?.platforms
        .where((item) => item.id == song.source)
        .firstOrNull;
    return provider?.qualityNames[quality] ?? '';
  }

  Future<void> selectPlatformQuality(
    MusicSource source,
    PluginProvider provider,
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

  static List<String> _manifestQualities(PluginManifest manifest) => manifest
      .providers
      .where((provider) => provider.canResolve)
      .expand((provider) => provider.qualities)
      .toSet()
      .toList();

  MusicSource? get selectedSource =>
      enabledSources
          .where((source) => source.id == _selectedSourceId)
          .firstOrNull ??
      enabledSources.firstOrNull;

  List<Song> _localAudioSongs = [];
  Future<void>? _localAudioLoading;
  bool _localAudioReadable = true;

  List<LocalPlaylist> _cloudPlaylists = [];
  List<LocalPlaylist> get cloudPlaylists => List.unmodifiable(_cloudPlaylists);
  bool cloudLoading = false;
  String? cloudError;
  bool _cloudLoaded = false;
  Future<void>? _cloudSyncing;
  String? _syncedSessionToken;
  int _cloudGeneration = 0;

  bool get isCloudLoggedIn => Portal.isLoggedIn;

  List<LocalPlaylist> get localPlaylists {
    final local = LocalPlaylist.local.copyWith(songs: _localAudioSongs);
    if (_cloudPlaylists.isEmpty) return List.unmodifiable([local]);
    final result = List<LocalPlaylist>.of(_cloudPlaylists);
    final favIndex = result.indexWhere((item) => item.isFavorites);
    final insertAt = favIndex >= 0 ? favIndex + 1 : 0;
    result.insert(insertAt, local);
    return List.unmodifiable(result);
  }

  List<String> _searchHistory = [];
  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  Future<void>? _historyLoading;

  List<Song> _recentPlays = [];
  List<Song> get recentPlays => List.unmodifiable(_recentPlays);
  Future<void>? _recentPlaysLoading;

  List<SongPlayCount> _playCounts = [];
  Future<void>? _playCountsLoading;

  List<SongPlayCount> get playRanking {
    final ranking = _playCounts.asMap().entries.toList();
    // Server orders by play_count DESC, last_played_at DESC; local optimistic updates keep most recent first.
    ranking.sort((a, b) {
      final count = b.value.count.compareTo(a.value.count);
      return count != 0 ? count : a.key.compareTo(b.key);
    });
    return List.unmodifiable(ranking.map((entry) => entry.value));
  }

  void _requireCloudLogin() {
    if (!Portal.isLoggedIn) throw const PortalAuthRequiredException();
  }

  void _onPortalSessionChanged() {
    if (_disposed) return;
    final next = Portal.session.value;
    if (next == null) {
      _cloudGeneration++;
      _syncedSessionToken = null;
      _cloudPlaylists = [];
      _recentPlays = [];
      _playCounts = [];
      _cloudLoaded = false;
      cloudLoading = false;
      cloudError = null;
      _cloudSyncing = null;
      _recentPlaysLoading = null;
      _playCountsLoading = null;
      notifyListeners();
      return;
    }
    if (next.token != _syncedSessionToken) {
      _syncedSessionToken = next.token;
      _cloudLoaded = false;
      _recentPlaysLoading = null;
      _playCountsLoading = null;
      unawaited(syncCloudData(force: true));
    }
  }

  Song _rebindSong(Song song) {
    if (song.isLocalAudio) return song;
    String? resolvedId;
    if (song.sourceId != null &&
        sources.any((source) => source.id == song.sourceId)) {
      resolvedId = song.sourceId;
    } else if (song.sourcePluginId != null) {
      resolvedId = sources
          .where((source) => source.pluginId == song.sourcePluginId)
          .firstOrNull
          ?.id;
    }
    // Do not label an unknown origin as the active plugin: playback needs the
    // original provenance to know when its identifiers must be matched again.
    if (resolvedId == null) return song;
    if (resolvedId == song.sourceId) return song;
    return Song(
      id: song.id,
      title: song.title,
      artist: song.artist,
      source: song.source,
      album: song.album,
      cover: song.cover,
      playbackInfo: song.playbackInfo,
      url: song.url,
      duration: song.duration,
      identifiers: song.identifiers,
      qualities: song.qualities,
      dataQualities: song.dataQualities,
      sourceId: resolvedId,
      sourcePluginId: song.sourcePluginId,
    );
  }

  LocalPlaylist _rebindPlaylist(LocalPlaylist playlist) {
    if (playlist.remotePlaylist case final remote?) {
      String resolvedSourceId = remote.sourceId;
      if (resolvedSourceId.isEmpty || dataSource(resolvedSourceId) == null) {
        final candidates = [...enabledSources, ?_catalog?.source].where(
          (s) =>
              _platform(
                s,
                remote.provider,
              )?.capabilities.contains('playlist.detail') ==
              true,
        );
        final match =
            candidates
                .where((s) => s.pluginId == remote.sourcePluginId)
                .firstOrNull ??
            candidates.firstOrNull;
        resolvedSourceId = match?.id ?? remote.sourceId;
      }
      if (resolvedSourceId == remote.sourceId) return playlist;
      return playlist.copyWith(
        remotePlaylist: remote.withSource(sourceId: resolvedSourceId),
      );
    }
    return playlist.copyWith(songs: playlist.songs.map(_rebindSong).toList());
  }

  void _rebindCloudSources() {
    if (_cloudPlaylists.isEmpty &&
        _recentPlays.isEmpty &&
        _playCounts.isEmpty) {
      return;
    }
    _cloudPlaylists = _cloudPlaylists.map(_rebindPlaylist).toList();
    _recentPlays = _recentPlays.map(_rebindSong).toList();
    _playCounts = _playCounts
        .map(
          (entry) =>
              SongPlayCount(song: _rebindSong(entry.song), count: entry.count),
        )
        .toList();
  }

  Future<void> syncCloudData({bool force = false}) {
    final session = Portal.session.value;
    if (session == null) return Future.value();
    if (!force && _cloudLoaded) return Future.value();
    if (!force && _cloudSyncing != null) return _cloudSyncing!;
    final generation = ++_cloudGeneration;
    final token = session.token;
    cloudLoading = true;
    cloudError = null;
    if (!_disposed) notifyListeners();
    late final Future<void> task;
    task = (() async {
      try {
        final summary = await portalApi.fetchSummary();
        if (_disposed ||
            generation != _cloudGeneration ||
            Portal.session.value?.token != token) {
          return;
        }
        _cloudPlaylists = summary.playlists.map(_rebindPlaylist).toList();
        _recentPlays = summary.recentPlays.map(_rebindSong).toList();
        _playCounts = summary.playCounts
            .map(
              (entry) => SongPlayCount(
                song: _rebindSong(entry.song),
                count: entry.count,
              ),
            )
            .toList();
        _cloudLoaded = true;
        cloudError = null;
      } catch (error) {
        if (_disposed ||
            generation != _cloudGeneration ||
            Portal.session.value?.token != token) {
          return;
        }
        cloudError = error is ApiException ? error.message : '加载云端数据失败，请重试';
      } finally {
        if (identical(_cloudSyncing, task)) _cloudSyncing = null;
        if (!_disposed && generation == _cloudGeneration) {
          cloudLoading = false;
          notifyListeners();
        }
      }
    })();
    _cloudSyncing = task;
    return task;
  }

  Future<void> loadPlayCounts({bool force = false}) {
    if (!Portal.isLoggedIn) {
      if (_playCounts.isNotEmpty) {
        _playCounts = [];
        if (!_disposed) notifyListeners();
      }
      return Future.value();
    }
    if (!force && _playCountsLoading != null) return _playCountsLoading!;
    final generation = _cloudGeneration;
    final token = Portal.session.value?.token;
    final task = () async {
      try {
        final items = await portalApi.listPlayRanking();
        if (_disposed ||
            generation != _cloudGeneration ||
            Portal.session.value?.token != token) {
          return;
        }
        _playCounts = items
            .map(
              (entry) => SongPlayCount(
                song: _rebindSong(entry.song),
                count: entry.count,
              ),
            )
            .toList();
        notifyListeners();
      } catch (_) {
        // Keep previously loaded ranking if refresh fails temporarily.
      }
    }();
    _playCountsLoading = task;
    return task;
  }

  Future<void> loadRecentPlays({bool force = false}) {
    if (!Portal.isLoggedIn) {
      if (_recentPlays.isNotEmpty) {
        _recentPlays = [];
        if (!_disposed) notifyListeners();
      }
      return Future.value();
    }
    if (!force && _recentPlaysLoading != null) return _recentPlaysLoading!;
    final generation = _cloudGeneration;
    final token = Portal.session.value?.token;
    final task = () async {
      try {
        final items = await portalApi.listRecentPlays();
        if (_disposed ||
            generation != _cloudGeneration ||
            Portal.session.value?.token != token) {
          return;
        }
        _recentPlays = items.map(_rebindSong).toList();
        notifyListeners();
      } catch (_) {
        // Keep previously loaded recent plays if refresh fails temporarily.
      }
    }();
    _recentPlaysLoading = task;
    return task;
  }

  Future<void> clearRecentPlays() async {
    _requireCloudLogin();
    await portalApi.clearRecentPlays();
    _recentPlays = [];
    if (!_disposed) notifyListeners();
  }

  Future<void> _recordPlay(
    Song song, {
    bool recordRecent = true,
    bool incrementCount = true,
  }) async {
    if (!Portal.isLoggedIn || _disposed) return;
    final storedSong = _songForLocalLibrary(song);
    if (recordRecent) {
      _recentPlays.removeWhere((item) => sameTrackIdentity(item, storedSong));
      _recentPlays.insert(0, storedSong);
      if (_recentPlays.length > 100) {
        _recentPlays = _recentPlays.sublist(0, 100);
      }
    }
    if (incrementCount) {
      final index = _playCounts.indexWhere(
        (entry) => sameTrackIdentity(entry.song, storedSong),
      );
      final count = index < 0 ? 1 : _playCounts.removeAt(index).count + 1;
      _playCounts.insert(0, SongPlayCount(song: storedSong, count: count));
    }
    notifyListeners();
    await portalApi.recordPlay(
      storedSong,
      recordRecent: recordRecent,
      incrementCount: incrementCount,
    );
  }

  Future<void> loadSearchHistory() => _historyLoading ??= () async {
    _searchHistory = await storage.readSearchHistory();
    if (!_disposed) notifyListeners();
  }();

  Future<void> _saveSearchHistory() =>
      storage.saveSearchHistory(_searchHistory);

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

  Future<void> _loadLocalAudio({bool notify = true}) =>
      _localAudioLoading ??= () async {
        final stored = await storage.readLocalAudio();
        if (stored != null) {
          try {
            _localAudioSongs = List<Song>.of(decodeLocalAudioSongs(stored));
          } catch (_) {
            _localAudioReadable = false;
          }
        }
        if (notify && !_disposed) notifyListeners();
      }();

  Future<void> _ensureLocalAudioWritable() async {
    await _loadLocalAudio();
    if (!_localAudioReadable) throw const FormatException('无法读取本地歌曲数据');
  }

  Future<void> _saveLocalAudio() =>
      storage.saveLocalAudio(encodeLocalAudioSongs(_localAudioSongs));

  Future<void> createLocalPlaylist(String name, {Song? initialSong}) async {
    await createLocalPlaylistAndGetId(name, initialSong: initialSong);
  }

  Future<String> createLocalPlaylistAndGetId(
    String name, {
    Song? initialSong,
  }) async {
    _requireCloudLogin();
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const FormatException('请输入歌单名称');
    final created = _rebindPlaylist(
      await portalApi.createPlaylist(
        trimmed,
        initialTrack: initialSong == null
            ? null
            : _songForLocalLibrary(initialSong),
      ),
    );
    _cloudPlaylists = [
      ..._cloudPlaylists.where((item) => item.id != created.id),
      created,
    ];
    if (!_disposed) notifyListeners();
    return created.id;
  }

  String _playlistOriginKey(PlaylistEntry playlist) => playlist.originKey;

  LocalPlaylist? collectedPlaylist(PlaylistEntry playlist) {
    final key = _playlistOriginKey(playlist);
    return _cloudPlaylists
        .where(
          (item) =>
              item.originKey == key || item.remotePlaylist?.originKey == key,
        )
        .firstOrNull;
  }

  final Map<String, Future<String>> _playlistCollections = {};

  /// Saves external playlist metadata to the cloud database without storing its tracks.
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
    _requireCloudLogin();
    final existing = collectedPlaylist(playlist);
    if (existing != null) return existing.id;

    final sourcePluginId =
        playlist.sourcePluginId ?? dataSource(playlist.sourceId)?.pluginId;
    final created = _rebindPlaylist(
      await portalApi.collectPlaylist(
        playlist,
        sourcePluginId: sourcePluginId,
        trackCount: trackCount,
      ),
    );
    _cloudPlaylists = [
      ..._cloudPlaylists.where((item) => item.id != created.id),
      created,
    ];
    if (!_disposed) notifyListeners();
    return created.id;
  }

  Future<void> updateCollectedPlaylistTrackCount(
    PlaylistEntry playlist,
    int count,
  ) async {
    if (!Portal.isLoggedIn) return;
    final existing = collectedPlaylist(playlist);
    if (existing?.remotePlaylist == null ||
        existing?.remoteId == null ||
        existing!.remotePlaylist!.trackCount == count) {
      return;
    }
    final updated = _rebindPlaylist(
      await portalApi.updatePlaylist(existing.remoteId!, trackCount: count),
    );
    _cloudPlaylists = _cloudPlaylists
        .map((item) => item.id == existing.id ? updated : item)
        .toList();
    if (!_disposed) notifyListeners();
  }

  Future<void> renameLocalPlaylist(String id, String name) async {
    _requireCloudLogin();
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const FormatException('请输入歌单名称');
    if (id == LocalPlaylist.favoritesId || id == LocalPlaylist.localId) return;
    final existing = _cloudPlaylists.where((item) => item.id == id).firstOrNull;
    final remoteId = existing?.remoteId ?? int.tryParse(id);
    if (remoteId == null) throw const FormatException('歌单不存在');
    final updated = _rebindPlaylist(
      await portalApi.updatePlaylist(remoteId, name: trimmed),
    );
    _cloudPlaylists = _cloudPlaylists
        .map((item) => item.id == id ? updated : item)
        .toList();
    if (!_disposed) notifyListeners();
  }

  Future<void> deleteLocalPlaylist(String id) async {
    _requireCloudLogin();
    if (id == LocalPlaylist.favoritesId || id == LocalPlaylist.localId) return;
    final existing = _cloudPlaylists.where((item) => item.id == id).firstOrNull;
    final remoteId = existing?.remoteId ?? int.tryParse(id);
    if (remoteId == null) return;
    await portalApi.deletePlaylist(remoteId);
    _cloudPlaylists = _cloudPlaylists.where((item) => item.id != id).toList();
    if (!_disposed) notifyListeners();
  }

  Future<void> moveLocalPlaylist(String id, PlaylistMove move) async {
    _requireCloudLogin();
    if (id == LocalPlaylist.localId) return;
    final index = _cloudPlaylists.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final current = _cloudPlaylists[index];
    if (current.isFavorites) return;
    final categoryIndices = [
      for (var i = 0; i < _cloudPlaylists.length; i++)
        if (!_cloudPlaylists[i].isFavorites &&
            _cloudPlaylists[i].isCollected == current.isCollected)
          i,
    ];
    final categoryIndex = categoryIndices.indexOf(index);
    final destination = switch (move) {
      PlaylistMove.first => 0,
      PlaylistMove.up => (categoryIndex - 1).clamp(
        0,
        categoryIndices.length - 1,
      ),
      PlaylistMove.down => (categoryIndex + 1).clamp(
        0,
        categoryIndices.length - 1,
      ),
      PlaylistMove.last => categoryIndices.length - 1,
    };
    if (destination == categoryIndex) return;
    final previous = List<LocalPlaylist>.of(_cloudPlaylists);
    final reordered = List<LocalPlaylist>.of(_cloudPlaylists);
    final category = categoryIndices.map((i) => reordered[i]).toList();
    category.insert(destination, category.removeAt(categoryIndex));
    for (var i = 0; i < categoryIndices.length; i++) {
      reordered[categoryIndices[i]] = category[i];
    }
    final ids = reordered
        .map((item) => item.remoteId)
        .whereType<int>()
        .toList();
    if (ids.length != reordered.length) return;
    _cloudPlaylists = reordered;
    if (!_disposed) notifyListeners();
    try {
      await portalApi.reorderPlaylists(
        ids,
        category: current.isCollected ? 'collected' : 'custom',
      );
    } catch (_) {
      _cloudPlaylists = previous;
      if (!_disposed) notifyListeners();
      rethrow;
    }
  }

  Song _songForLocalLibrary(Song song) {
    final pluginId =
        song.sourcePluginId ??
        (isDataSource(song.sourceId) ? CatalogPlugin.id : null) ??
        sources
            .where((source) => source.id == song.sourceId)
            .firstOrNull
            ?.pluginId;
    return song.withSourcePluginId(pluginId);
  }

  Future<int> addLocalAudio(List<Song> songs) async {
    await _ensureLocalAudioWritable();
    final ids = _localAudioSongs.map((song) => song.id).toSet();
    final added = songs
        .where((song) => song.isLocalAudio && ids.add(song.id))
        .toList();
    if (added.isEmpty) return 0;
    final previous = List<Song>.of(_localAudioSongs);
    _localAudioSongs = [..._localAudioSongs, ...added];
    try {
      await _saveLocalAudio();
    } catch (_) {
      _localAudioSongs = previous;
      if (!_disposed) notifyListeners();
      rethrow;
    }
    if (!_disposed) notifyListeners();
    return added.length;
  }

  Future<void> addSongToPlaylist(String id, Song song) async {
    if (id == LocalPlaylist.localId) throw const FormatException('请从本地歌曲页面导入');
    _requireCloudLogin();
    final isFav = id == LocalPlaylist.favoritesId;
    final target = _cloudPlaylists
        .where((item) => isFav ? item.isFavorites : item.id == id)
        .firstOrNull;
    if (target?.remotePlaylist != null) {
      throw const FormatException('收藏的歌单不能编辑歌曲');
    }
    final remoteId = target?.remoteId ?? (isFav ? null : int.tryParse(id));
    if (!isFav && remoteId == null) {
      throw const FormatException('歌单不存在');
    }
    final storedSong = _songForLocalLibrary(song);
    final res = await portalApi.addTrack(
      playlistId: remoteId,
      favorites: isFav,
      track: storedSong,
    );
    if (target != null) {
      _cloudPlaylists = _cloudPlaylists
          .map(
            (item) =>
                item.id == target.id &&
                    !item.songs.any(
                      (existing) => sameTrackIdentity(existing, storedSong),
                    )
                ? item.copyWith(songs: [...item.songs, storedSong])
                : item,
          )
          .toList();
    } else if (isFav) {
      _cloudPlaylists = [
        LocalPlaylist.favorites.copyWith(
          remoteId: res.playlistId,
          songs: [storedSong],
        ),
        ..._cloudPlaylists,
      ];
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> removeSongFromPlaylist(String id, Song song) async {
    if (id == LocalPlaylist.localId) {
      await _ensureLocalAudioWritable();
      final previous = List<Song>.of(_localAudioSongs);
      _localAudioSongs = _localAudioSongs
          .where((existing) => !sameTrackIdentity(existing, song))
          .toList();
      if (_localAudioSongs.length == previous.length) return;
      try {
        await _saveLocalAudio();
      } catch (_) {
        _localAudioSongs = previous;
        if (!_disposed) notifyListeners();
        rethrow;
      }
      if (!_disposed) notifyListeners();
      return;
    }
    _requireCloudLogin();
    final isFav = id == LocalPlaylist.favoritesId;
    final target = _cloudPlaylists
        .where((item) => isFav ? item.isFavorites : item.id == id)
        .firstOrNull;
    if (target?.remotePlaylist != null) {
      throw const FormatException('收藏的歌单不能编辑歌曲');
    }
    final remoteId = target?.remoteId ?? (isFav ? null : int.tryParse(id));
    if (!isFav && remoteId == null) return;
    await portalApi.removeTrack(
      playlistId: remoteId,
      favorites: isFav,
      track: song,
    );
    _cloudPlaylists = _cloudPlaylists
        .map(
          (item) => (isFav ? item.isFavorites : item.id == id)
              ? item.copyWith(
                  songs: item.songs
                      .where((existing) => !sameTrackIdentity(existing, song))
                      .toList(),
                )
              : item,
        )
        .toList();
    if (!_disposed) notifyListeners();
  }

  bool isFavorite(Song song) =>
      _cloudPlaylists
          .where((item) => item.isFavorites)
          .firstOrNull
          ?.songs
          .any((item) => sameTrackIdentity(item, song)) ??
      false;

  List<Song> queue = [];
  List<SearchSection> searchSections = [];
  final _searchScripts = <String, Future<String>>{};
  List<PluginProvider> searchProviders = [];
  List<PluginProvider> recommendationProviders = [];
  String? selectedProvider;
  String? error;
  bool hasSearched = false;
  String? searchQuery;
  int searchSelectedTab = 0;
  double searchScrollOffset = 0;
  SearchGroupSelection? searchGroup;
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
  int get searchGeneration => _searchGeneration;
  int _playGeneration = 0;
  PluginCancellationToken? _playCancellation;
  PluginStreamServer? _pluginStreamServer;
  int? _loadingSourceGeneration;
  bool _openingAudioSource = false;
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
  final Set<String> _attemptedDirectSources = {};
  final Set<(String, String)> _attemptedPlatforms = {};
  Song? _platformFallbackOriginal;
  Song? _activePlaybackSong;
  MusicSource? _activePlaybackSource;
  Song? _matchedPlaybackOriginal;
  Song? _matchedPlaybackSong;
  String? _matchedPlaybackSourceId;
  bool _qualityStartPlaying = true;
  Duration _loadingPlaybackPosition = Duration.zero;
  int _playbackAttempt = 1;
  bool _retryRemoteAudio = false;
  bool _handlingPlayerError = false;
  int? _deferredPlayerFailure;
  AudioSource? _loadedCachedSource;

  MusicSource? _resolvedPlaybackSourceFor(Song song) {
    final active = _activePlaybackSource;
    if (active != null &&
        _activePlaybackSong != null &&
        sameSong(_activePlaybackSong!, song) &&
        enabledSources.any((s) => s.id == active.id) &&
        _platform(active, song.source)?.canResolve == true) {
      return active;
    }
    return _playbackSourceFor(song);
  }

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
  ({List<String> qualities, String? preferred, bool noMatch})
  downloadQualitiesForSong(Song song) {
    if (song.url != null) {
      return (qualities: const [], preferred: null, noMatch: false);
    }
    final source = _resolvedPlaybackSourceFor(song);
    final provider = source?.platforms
        .where((item) => item.id == song.source && item.canResolve)
        .firstOrNull;
    if (source == null || provider == null) {
      return (qualities: const [], preferred: null, noMatch: false);
    }
    final qualities = _qualitiesForSong(song, source, provider);
    final playing = current;
    final preferred =
        playing != null &&
            sameSong(playing, song) &&
            playing.sourceId == song.sourceId
        ? currentSongQuality
        : null;
    return (
      qualities: qualities,
      noMatch: _requiresQualityMatch(song, provider) && qualities.isEmpty,
      preferred: _initialSongQuality(
        preferred ?? qualityForPlatform(source, provider),
        provider,
        qualities,
      ),
    );
  }

  bool _requiresQualityMatch(Song song, PluginProvider provider) =>
      song.dataQualities.isNotEmpty && provider.qualities.isNotEmpty;

  bool _sameOriginPlugin(Song song, MusicSource source) =>
      song.sourcePluginId != null
      ? song.sourcePluginId == source.pluginId
      : song.sourceId == source.id;

  List<String> _qualitiesForSong(
    Song song,
    MusicSource source,
    PluginProvider provider,
  ) {
    final fromData = song.dataQualities.isNotEmpty;
    final available = fromData
        ? song.dataQualities.toSet()
        : _sameOriginPlugin(song, source)
        ? song.qualities.toSet()
        : const <String>{};
    return provider.qualities
        .where((id) {
          if (!provider.qualityNames.containsKey(id)) return false;
          final key = fromData ? provider.qualitySourceIds[id] ?? id : id;
          return available.isEmpty || available.contains(key);
        })
        .toSet()
        .toList();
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

  String? _initialSongQuality(
    String? preferred,
    PluginProvider provider,
    List<String> qualities,
  ) {
    if (qualities.contains(preferred)) return preferred;
    final ordered = provider.qualities;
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

  void _prepareRestoredSongQualities() {
    final song = current;
    if (song == null || song.url != null || song.sourceId == null) return;
    final source = _resolvedPlaybackSourceFor(song);
    if (source == null) return;
    final provider = source.platforms
        .where((item) => item.id == song.source && item.canResolve)
        .firstOrNull;
    if (provider == null) return;
    _qualitySong = song;
    _songQualities = _qualitiesForSong(song, source, provider);
    _currentQuality = _initialSongQuality(
      qualityForPlatform(source, provider),
      provider,
      _songQualities,
    );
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
    final source = _resolvedPlaybackSourceFor(song);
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
      playbackSource: _resolvedPlaybackSourceFor(song),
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
    final generation = _playGeneration;
    await Future<void>.delayed(playbackRetryDelay);
    if (_disposed || generation != _playGeneration) return true;
    _unavailableQuality ??= _currentQuality;
    await _playSong(
      song,
      index,
      position: position,
      requestedQuality: next,
      startPlaying: startPlaying,
      preserveQualityAttempts: true,
      preservePlatformAttempts: true,
      playbackSource: _resolvedPlaybackSourceFor(song),
    );
    return true;
  }

  Future<bool> _retryNextDirectSource(
    Song song,
    int index, {
    Duration? position,
    required bool startPlaying,
  }) async {
    final original = _platformFallbackOriginal;
    if (original == null ||
        !sameSong(original, song) ||
        song.isLocalAudio ||
        song.url != null ||
        _localDownloads.containsKey(_songKey(song))) {
      return false;
    }
    final next = _directPlaybackSourcesFor(original)
        .where((source) => !_attemptedDirectSources.contains(source.id))
        .firstOrNull;
    if (next == null) return false;
    await _playSong(
      original,
      index,
      position: position,
      startPlaying: startPlaying,
      preservePlatformAttempts: true,
      playbackSource: next,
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
        original.title.trim().isEmpty ||
        original.artist.trim().isEmpty ||
        song.isLocalAudio ||
        song.url != null ||
        _localDownloads.containsKey(_songKey(song))) {
      return false;
    }
    final generation = _playGeneration;
    final candidates = _fallbackSearchCandidates();
    final currentIndex = candidates.indexWhere(
      (item) =>
          item.source.id == original.sourceId &&
          _sameOriginPlugin(original, item.source) &&
          item.provider.id == original.source,
    );
    if (currentIndex >= 0) {
      candidates.addAll(candidates.sublist(0, currentIndex));
      candidates.removeRange(0, currentIndex + 1);
    } else {
      final samePlatform = candidates
          .where((item) => item.provider.id == original.source)
          .toList();
      final otherPlatforms = candidates
          .where((item) => item.provider.id != original.source)
          .toList();
      candidates
        ..clear()
        ..addAll(samePlatform)
        ..addAll(otherPlatforms);
    }
    String normalizeTitle(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    String normalizeArtist(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'[\s、,，/&]+'), '');
    for (final candidate in candidates) {
      if (!_attemptedPlatforms.add((
        candidate.source.id,
        candidate.provider.id,
      ))) {
        continue;
      }
      try {
        final script = await _pluginScript(candidate.searchSourceId);
        if (_disposed || generation != _playGeneration) return true;
        final page = await runtime.search(
          cancellationToken: _playCancellation,
          type: candidate.searchType,
          script: script,
          providerId: candidate.provider.id,
          query: '${original.title} ${original.artist}',
          silent: true,
        );
        if (_disposed || generation != _playGeneration) return true;
        final fromData = candidate.searchSourceId != candidate.source.id;
        bool canRetry(Song item) {
          final provider = candidate.provider;
          final source = candidate.source;
          if (item.id.isEmpty || item.source != provider.id) return false;
          final qualities = _qualitiesForSong(item, source, provider);
          if (_requiresQualityMatch(item, provider) && qualities.isEmpty) {
            return false;
          }
          // A different plugin can supply new resolve inputs for the same ID.
          return !sameTrackIdentity(original, item) ||
              !_attemptedDirectSources.contains(source.id) ||
              !mapEquals(item.identifiers, original.identifiers) ||
              !listEquals(
                qualities,
                _qualitiesForSong(original, source, provider),
              );
        }

        final match = _pluginItems(page)
            .map(
              (item) => Song.fromPlugin(
                item,
                sourceId: candidate.source.id,
                fromData: fromData,
              ),
            )
            .where(canRetry)
            .where(
              (item) =>
                  normalizeTitle(item.title) ==
                      normalizeTitle(original.title) &&
                  normalizeArtist(item.artist) ==
                      normalizeArtist(original.artist),
            )
            .firstOrNull;
        if (match == null) continue;
        if (index >= 0 &&
            index < queue.length &&
            sameSong(queue[index], song)) {
          queue[index] = match;
          if (_playlistSession) _knownPlaylistSongs.add(_songKey(match));
        } else if (index >= 0) {
          return true;
        }
        await _playSong(
          match,
          index,
          position: position,
          startPlaying: startPlaying,
          preservePlatformAttempts: true,
          playbackSource: candidate.source,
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
          _retryRemoteAudio &&
          _playbackAttempt < maxPlaybackAttempts) {
        await Future<void>.delayed(playbackRetryDelay);
        if (_disposed || generation != _playGeneration) return;
        await _playSong(
          song,
          _detachedCurrent ? -1 : queueIndex,
          requestedQuality: _currentQuality,
          position: player.position,
          playbackAttempt: _playbackAttempt + 1,
          preserveQualityAttempts: true,
          preservePlatformAttempts: true,
          playbackSource: _activePlaybackSource,
        );
        return;
      }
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
          await _retryNextDirectSource(
            song,
            _detachedCurrent ? -1 : queueIndex,
            position: player.position,
            startPlaying: _qualityStartPlaying,
          )) {
        return;
      }
      if (song != null &&
          !(_matchedPlaybackOriginal != null &&
              sameSong(_matchedPlaybackOriginal!, song)) &&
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

  Timer? _bufferingTimer;
  StreamSubscription<PlayerState>? _processingSubscription;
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

  void _cancelPlayRequest() {
    _bufferingTimer?.cancel();
    _playCancellation?.cancel();
    _playCancellation = null;
    _pluginStreamServer?.close();
    _pluginStreamServer = null;
  }

  Future<void>? _interruptSourceLoad({bool stop = false}) {
    if (_loadingSourceGeneration == null && !stop) {
      return _interruptingSourceLoad;
    }
    _loadingSourceGeneration = null;
    final opening = _openingAudioSource;
    _openingAudioSource = false;
    // Dispose the interrupted player immediately. Its internal load lock
    // must not hold up the next source.
    if (opening && _recoveryPlayerFactory != null && !player.playing) {
      _replaceStalledPlayer(player);
      return null;
    }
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
    unawaited(Future<void>.sync(stalled.dispose).catchError((Object _) {}));
  }

  (String, String, String?) _songKey(Song song) =>
      (song.id, song.source, song.sourceId);

  bool _samePlaylist(PlaylistEntry a, PlaylistEntry b) =>
      a.sourceId == b.sourceId && a.provider == b.provider && a.id == b.id;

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
    await Future.wait([
      downloads.load(),
      _loadLocalAudio(notify: false),
      Portal.initialize(verifyRemote: false),
    ]);
    if (_disposed) return;
    try {
      _catalog = await catalogStore.read();
    } catch (error, stack) {
      DiagnosticLog.instance.record('读取平台数据失败', error, stack: stack);
    }
    if (_disposed) return;
    sources = [];
    final savedSources = await storage.readSources().catchError(
      (_) => <String>[],
    );
    for (final value in savedSources) {
      try {
        final json = jsonDecode(value) as Map<String, dynamic>;
        final source = MusicSource.fromJson(json);
        if (!_supportedUserPlugin(source)) continue;
        if (!source.isAdapter && json['disabled'] == true) {
          _disabledSources.add(source.id);
        }
        sources.add(source);
      } catch (_) {
        // A malformed entry must not hide the remaining plugins.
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
    for (final source in sources) {
      if (activationError(source) != null) _disabledSources.add(source.id);
    }
    _selectedSourceId = selectedSource?.id;
    if (enabledSources.length > 1) {
      _activateOnly(selectedSource!);
      await Future.wait([_saveSources(), _saveSelectedSource()]);
    }
    await Future.wait([_loadProviders(), _restoreQueue()]);
    if (_disposed) return;
    _prepareRestoredSongQualities();
    if (_disposed) return;
    _bindPlayerListeners();
    _catalogStarted = true;
    unawaited(_startCatalogRequest());
    if (Portal.session.value case final session?) {
      _syncedSessionToken = session.token;
      unawaited(syncCloudData(force: true));
    }
    notifyListeners();
  }

  String _playbackLogContext(Song? song) =>
      '歌曲: ${song?.title ?? "未知"} / ${song?.artist ?? "未知"}; 音源: ${song?.source ?? "未知"}; 音质: ${_currentQuality ?? "未知"}; 进度: ${player.position}';

  void _bindPlayerListeners() {
    _processingSubscription?.cancel();
    _positionSubscription?.cancel();
    _errorSubscription?.cancel();
    _bufferingTimer?.cancel();
    ProcessingState? previous;
    _processingSubscription = player.playerStateStream.listen((state) {
      _bufferingTimer?.cancel();
      if (state.playing && state.processingState == ProcessingState.buffering) {
        final generation = _playGeneration;
        _bufferingTimer = Timer(sourceLoadTimeout, () {
          if (_disposed ||
              generation != _playGeneration ||
              !player.playing ||
              player.processingState != ProcessingState.buffering ||
              resolvingSong != null ||
              _restoredPlayback) {
            return;
          }
          DiagnosticLog.instance.record(
            '播放缓冲超时',
            TimeoutException('持续缓冲', sourceLoadTimeout),
            context: _playbackLogContext(current),
          );
          unawaited(_handlePlayerFailure(generation));
        });
      }
      final changed = previous != state.processingState;
      previous = state.processingState;
      if (changed &&
          state.processingState == ProcessingState.completed &&
          resolvingSong == null &&
          current != null) {
        unawaited(nextTrack(automatic: true));
      }
    });
    _positionSubscription = player.positionStream.listen((position) {
      if (_restoredPlayback || current == null || resolvingSong != null) return;
      _restoredPosition = position;
      _positionSaveTimer ??= Timer(const Duration(seconds: 2), () {
        _positionSaveTimer = null;
        if (!_storageInitialized ||
            resolvingSong != null ||
            _restoredPlayback) {
          return;
        }
        unawaited(
          storage
              .savePlaybackPosition(_restoredPosition.inMilliseconds)
              .catchError((Object error) {
                DiagnosticLog.instance.record('保存播放进度失败', error);
              }),
        );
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

  Future<void> _dataChanged() async {
    _clearSearch();
    clearRecommendationCache();
    _lyricsCache.clear();
    _rebindCloudSources();
    await _loadProviders();
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadProviders() async {
    if (_catalogStarted && selectedSource != null && needsCatalog) {
      unawaited(ensureCatalog());
    }
    _sourceRevision++;
    searchProviders = [];
    recommendationProviders = [];
    selectedProvider = null;
    final active = browsingSource;
    if (active == null) return;
    final providers = _browsePlatforms(active);
    // Stored manifests must also use the current protocol's capabilities.
    if (providers.any(
      (provider) =>
          !provider.capabilities.every(PluginProvider.methods.containsKey),
    )) {
      return;
    }
    recommendationProviders = providers.where((p) => p.canDiscover).toList();
    searchProviders = providers
        .where((provider) => provider.canSearch)
        .toList();
    final savedProvider = _selectedProviders[active.id];
    selectedProvider =
        providers
            .where((provider) => provider.canSearch || provider.canDiscover)
            .where((provider) => provider.id == savedProvider)
            .firstOrNull
            ?.id ??
        searchProviders.firstOrNull?.id ??
        recommendationProviders.firstOrNull?.id;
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
  }

  Future<(MusicSource, String)> _recommendationSource(String providerId) async {
    final source = discoverySource(providerId);
    if (_platform(source, providerId)?.canDiscover != true || source == null) {
      throw const FormatException('发现插件未配置');
    }
    final script = await _pluginScript(source.id);
    return (source, script);
  }

  String _recommendationCacheKey({
    required MusicSource source,
    required String script,
    required String providerId,
  }) => jsonEncode([
    source.id,
    source.pluginId,
    source.version,
    script.hashCode,
    providerId,
  ]);

  Future<T> _cachedRecommendation<T extends Object>(
    String key,
    PluginCancellationToken? cancellationToken,
    Future<T> Function() load,
  ) async {
    final now = DateTime.now();
    _recommendationCache.removeWhere(
      (_, entry) => !entry.expiresAt.isAfter(now),
    );
    final cached = _recommendationCache[key];
    if (cached != null) return cached.value as T;
    final requestKey = (key, cancellationToken);
    final pending = _recommendationRequests[requestKey];
    if (pending != null) return (await pending) as T;

    final generation = _recommendationCacheGeneration;
    final request = load();
    _recommendationRequests[requestKey] = request;
    try {
      final value = await request;
      if (cancellationToken?.isCancelled != true &&
          generation == _recommendationCacheGeneration) {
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
      if (identical(_recommendationRequests[requestKey], request)) {
        _recommendationRequests.remove(requestKey);
      }
    }
  }

  void clearRecommendationCache() {
    _recommendationCacheGeneration++;
    _recommendationCache.clear();
    _recommendationRequests.clear();
  }

  Future<List<Map<String, dynamic>>> discover(
    String providerId, {
    PluginCancellationToken? cancellationToken,
  }) async {
    final (source, script) = await _recommendationSource(providerId);
    return _cachedRecommendation(
      _recommendationCacheKey(
        source: source,
        script: script,
        providerId: providerId,
      ),
      cancellationToken,
      () async {
        final result = await runtime.discover(
          cancellationToken: cancellationToken,
          script: script,
          providerId: source.aggregate?.id == providerId ? null : providerId,
        );
        if (dataSource(source.id) != source) {
          throw const FormatException('音源已删除');
        }
        return List<Map<String, dynamic>>.from(result['sections'] as List);
      },
    );
  }

  Future<(List<Map<String, dynamic>>, String?)> discoveryPlaylists(
    String sourceId,
    String providerId,
    String category, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
  }) async {
    final source = dataSource(sourceId);
    if (source == null) throw const FormatException('音源已删除');
    final script = await _pluginScript(source.id);
    final result = await runtime.playlistList(
      script: script,
      providerId: providerId == source.aggregate?.id ? null : providerId,
      category: category,
      cancellationToken: cancellationToken,
      cursor: cursor,
    );
    if (dataSource(source.id) != source) {
      throw const FormatException('音源已删除');
    }
    return (_pluginItems(result), result['nextCursor'] as String?);
  }

  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
  }) => _collectionSongs(
    playlist,
    cursor: cursor,
    cancellationToken: cancellationToken,
  );

  Future<(List<Song>, String?)> rankSongs(
    PlaylistEntry rank, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
  }) => _collectionSongs(
    rank,
    cursor: cursor,
    isRank: true,
    cancellationToken: cancellationToken,
  );

  Future<(List<Song>, String?)> _collectionSongs(
    PlaylistEntry playlist, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
    bool isRank = false,
  }) async {
    final source = dataSource(playlist.sourceId);
    if (source == null ||
        _platform(source, playlist.provider)?.capabilities.contains(
              isRank ? 'rank.detail' : 'playlist.detail',
            ) !=
            true) {
      throw FormatException(isRank ? '榜单插件未配置' : '歌单插件未配置');
    }
    final script = await _pluginScript(source.id);
    final load = isRank ? runtime.chartTracks : runtime.playlistGet;
    final result = await load(
      script: script,
      providerId: playlist.provider,
      id: playlist.id,
      cancellationToken: cancellationToken,
      cursor: cursor,
    );
    if (dataSource(source.id) != source) {
      throw const FormatException('音源已删除');
    }
    return (
      _pluginItems(result)
          .map((item) => dataSong(item, source.id))
          .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
          .toList(),
      result['nextCursor'] as String?,
    );
  }

  List<Map<String, dynamic>> _pluginItems(Map<String, dynamic> result) {
    if (result['items'] is! List) throw const FormatException('插件返回的数据无效');
    return (result['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> selectProvider(String id) async {
    if (![
      ...searchProviders,
      ...recommendationProviders,
    ].any((provider) => provider.id == id)) {
      return;
    }
    selectedProvider = id;
    final source = browsingSource;
    if (source != null) _selectedProviders[source.id] = id;
    _clearSearch();
    notifyListeners();
    if (_storageInitialized && source != null) {
      await storage.saveSelectedProviders(_selectedProviders);
    }
  }

  final _searchRequests = <PluginCancellationToken>{};

  void _cancelSearchRequests() {
    _searchGeneration++;
    for (final request in _searchRequests) {
      request.cancel();
    }
    _searchRequests.clear();
  }

  void _clearSearch() {
    _cancelSearchRequests();
    searchSections = [];
    _searchScripts.clear();
    error = null;
    hasSearched = false;
    searchQuery = null;
    searchSelectedTab = 0;
    searchScrollOffset = 0;
    searchGroup = null;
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
    if (!source.isAdapter && sources.contains(source)) {
      await enableSource(source, true);
    }
  }

  Future<void> search(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) return;
    _clearSearch();
    final generation = _searchGeneration;
    hasSearched = true;
    searchQuery = query;
    final source = browsingSource;
    final provider = searchProviders
        .where((p) => p.id == selectedProvider)
        .firstOrNull;
    if (source == null || provider == null) {
      error = '当前暂无可用的搜索平台';
      notifyListeners();
      return;
    }
    final sections = provider.searchTypes
        .map(
          (t) => SearchSection(
            t,
            _catalogOrigin(source, provider.id)!.id,
            provider.id == PluginProvider.aggregateId ? null : provider.id,
          ),
        )
        .toList();
    searchSections = sections;
    notifyListeners();
    // Limit concurrent plugin runtimes when a provider declares many types.
    final pending = sections.where((s) => !s.category.fromSongs).iterator;
    Future<void> worker() async {
      while (!_disposed &&
          generation == _searchGeneration &&
          pending.moveNext()) {
        await loadSearchPage(pending.current);
      }
    }

    await Future.wait(List.generate(min(3, sections.length), (_) => worker()));
  }

  Future<void> loadSearchPage(SearchSection section) async {
    if (section.category.fromSongs) return;
    final query = searchQuery;
    final cursor = section.nextCursor;
    if (query == null ||
        section.loading ||
        !searchSections.contains(section) ||
        (section.pages.isNotEmpty &&
            (cursor == null || !section.category.paginated))) {
      return;
    }
    final generation = _searchGeneration;
    final token = PluginCancellationToken();
    _searchRequests.add(token);
    section.loading = true;
    section.failed = false;
    notifyListeners();
    try {
      final script = await _searchScripts.putIfAbsent(
        section.sourceId,
        () => _pluginScript(section.sourceId),
      );
      if (_disposed || generation != _searchGeneration) return;
      final page = await runtime.search(
        script: script,
        cancellationToken: token,
        providerId: section.providerId,
        query: query,
        type: section.category.type,
        cursor: cursor,
      );
      if (_disposed || generation != _searchGeneration) return;
      final items = _pluginItems(page);
      final next = section.category.paginated
          ? page['nextCursor'] as String?
          : null;
      if (next != null &&
          (items.isEmpty || next == cursor || section.cursors.contains(next))) {
        throw const FormatException('分页游标无效');
      }
      if (cursor != null) section.cursors.add(cursor);
      if (items.isNotEmpty || section.pages.isEmpty) section.pages.add(items);
      section.nextCursor = next;
    } catch (_) {
      if (!token.isCancelled) section.failed = true;
    } finally {
      _searchRequests.remove(token);
      section.loading = false;
      if (!_disposed && generation == _searchGeneration) notifyListeners();
    }
  }

  Future<List<int>?> _pickSourceFile(VoidCallback? onProcessing) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['js'],
    );
    if (file == null) return null;
    onProcessing?.call();
    final size = await file.length();
    if (size != null && size > maxSourceBytes) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    return file.readAsBytes();
  }

  static MusicSource _sourceFromManifest(
    String id,
    PluginManifest manifest, [
    String? adapterId,
  ]) => MusicSource(
    id: id,
    name: manifest.name,
    version: manifest.version,
    author: manifest.author,
    pluginId: manifest.id,
    isAdapter: manifest.isAdapter,
    adapterId: adapterId,
    qualities: _manifestQualities(manifest),
    platforms: manifest.providers,
    aggregate: manifest.aggregate,
    providers: manifest.providers
        .where((provider) => provider.canSearch)
        .map((provider) => provider.name)
        .toList(),
  );

  Future<SourceImportResult> importSource({
    List<int>? fileBytes,
    VoidCallback? onProcessing,
    Future<MusicSource?> Function(List<MusicSource>)? chooseAdapter,
    String? url,
    required Future<bool> Function(
      PluginManifest manifest,
      MusicSource? existing,
    )
    confirm,
  }) async {
    if (fileBytes != null || url != null) onProcessing?.call();
    final bytes =
        fileBytes ??
        (url == null
            ? await _pickSourceFile(onProcessing)
            : await downloadSource(url));
    if (bytes == null) return SourceImportResult.cancelled;
    if (bytes.isEmpty || bytes.length > maxSourceBytes) {
      throw const FormatException('请选择小于 4 MB 的插件文件');
    }
    final raw = utf8.decode(bytes);
    MusicSource? adapter;
    late final PluginManifest manifest;
    try {
      manifest = await PluginEngine.inspect(raw);
    } on FormatException {
      if (chooseAdapter == null) rethrow;
      final choices = sources.where((s) => s.isAdapter).toList();
      if (choices.isEmpty) {
        throw const FormatException('无法识别插件，请检查文件或先导入对应的适配器');
      }
      adapter = await chooseAdapter(choices);
      if (adapter == null) return SourceImportResult.cancelled;
      onProcessing?.call();
      if (!choices.contains(adapter) || _adapter(adapter.pluginId) != adapter) {
        throw const FormatException('适配器已变更，请重试');
      }
      manifest = await PluginEngine.inspect(
        await _bindAdapter(adapter.pluginId, raw),
      );
    }
    _validateUserPlugin(manifest, adapter?.pluginId);
    await _requirePlaybackCatalog(manifest);
    if (_disposed) return SourceImportResult.cancelled;
    final existing = sources
        .where((source) => source.pluginId == manifest.id)
        .firstOrNull;
    if (existing != null) {
      if (existing.isAdapter != manifest.isAdapter ||
          existing.adapterId != adapter?.pluginId) {
        throw const FormatException('该标识已绑定其他插件类型或适配器');
      }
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
      final replaced = await _replaceSource(
        existing,
        bytes,
        manifest,
        (incoming) => confirm(incoming, existing),
      );
      return replaced
          ? SourceImportResult.replaced
          : SourceImportResult.cancelled;
    }
    if (!await confirm(manifest, null) || _disposed) {
      return SourceImportResult.cancelled;
    }
    if (adapter != null && _adapter(adapter.pluginId) != adapter) {
      throw const FormatException('适配器已变更，请重试');
    }
    if (sources.any((source) => source.pluginId == manifest.id)) {
      throw const FormatException('该音源已导入，请重试');
    }
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/plugins',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$id.js').writeAsBytes(bytes, flush: true);
    final hadSource = selectedSource != null;
    final added = _sourceFromManifest(id, manifest, adapter?.pluginId);
    if (!added.isAdapter && (hadSource || activationError(added) != null)) {
      _disabledSources.add(id);
    }
    sources = [...sources, added];
    final selected = !hadSource && selectedSource != null;
    if (selected) _selectedSourceId = id;
    await Future.wait([
      _saveSources(),
      if (selected) _saveSelectedSource(),
      if (selected) _dataChanged(),
    ]);
    if (!_disposed) notifyListeners();
    return SourceImportResult.imported;
  }

  Future<SourceUpdateResult> updateSource(
    MusicSource source, {
    required Future<bool> Function(PluginManifest manifest) confirm,
  }) async {
    final installed = sources
        .where(
          (item) => item.id == source.id && item.pluginId == source.pluginId,
        )
        .firstOrNull;
    if (installed == null) throw const FormatException('音源已删除');
    final script = await _pluginScript(installed.id);
    final url = await PluginEngine.inspectUpdateUrl(script);
    if (url == null) throw const FormatException('该音源未提供在线更新');
    final bytes = await downloadSource(url.toString());
    final raw = utf8.decode(bytes);
    final manifest = await PluginEngine.inspect(
      installed.adapterId == null
          ? raw
          : await _bindAdapter(installed.adapterId!, raw),
    );
    if (manifest.id != installed.pluginId) {
      throw const FormatException('音源标识不一致');
    }
    if (_disposed || !sources.contains(installed)) {
      return SourceUpdateResult.cancelled;
    }
    final comparison = compareSourceVersions(
      manifest.version,
      installed.version,
    );
    _validateUserPlugin(manifest, installed.adapterId);
    if (manifest.version == installed.version ||
        (comparison != null && comparison <= 0)) {
      return SourceUpdateResult.upToDate;
    }
    final applied = await _replaceSource(installed, bytes, manifest, confirm);
    return applied ? SourceUpdateResult.updated : SourceUpdateResult.cancelled;
  }

  Future<bool> _replaceSource(
    MusicSource source,
    List<int> bytes,
    PluginManifest manifest,
    Future<bool> Function(PluginManifest manifest) confirm,
  ) async {
    _validateUserPlugin(manifest, source.adapterId);
    if (manifest.id != source.pluginId ||
        manifest.isAdapter != source.isAdapter) {
      throw const FormatException('所选文件与当前音源不匹配');
    }
    final enabled = pluginEnabled(source);
    final snapshot = sources;
    await _requirePlaybackCatalog(manifest);
    if (_disposed || !sources.contains(source)) return false;
    if (!await confirm(manifest) || _disposed) return false;
    if (enabled != pluginEnabled(source) || sources != snapshot) {
      throw const FormatException('插件状态已变化，请重试');
    }
    if (!sources.contains(source)) {
      throw const FormatException('音源已删除或变更，请重试');
    }
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/plugins',
    );
    await dir.create(recursive: true);
    final updated = _sourceFromManifest(source.id, manifest, source.adapterId);
    final replacements = {source: updated};
    if (source.isAdapter) {
      final script = utf8.decode(bytes);
      for (final item in sources.where((s) => s.adapterId == source.pluginId)) {
        final raw = await File('${dir.path}/${item.id}.js').readAsString();
        final result = await PluginEngine.inspect(
          PluginEngine.bind(script, raw),
        );
        _validateUserPlugin(result, source.pluginId);
        final next = _sourceFromManifest(item.id, result, source.pluginId);
        if (result.id != item.pluginId || result.isAdapter) {
          throw FormatException('新版适配器与「${item.name}」不兼容');
        }
        await _requirePlaybackCatalog(result);
        replacements[item] = next;
      }
    }
    final temporary = File(
      '${dir.path}/${source.id}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (_disposed || !sources.contains(source)) {
        return false;
      }
      if (snapshot != sources || enabled != pluginEnabled(source)) {
        throw const FormatException('插件状态或类型已变化，请重新导入');
      }
      for (final item in sources.where(pluginEnabled)) {
        final error = activationError(replacements[item] ?? item);
        if (error != null) {
          throw FormatException('更新后「${item.name}」无法启用：$error');
        }
      }
      await temporary.rename('${dir.path}/${source.id}.js');
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    sources = [for (final item in sources) replacements[item] ?? item];
    var saveQualities = false;
    for (final item in replacements.values) {
      final preferences = _platformQualities[item.id];
      if (preferences == null) continue;
      preferences.removeWhere(
        (id, quality) => !item.platforms.any(
          (provider) =>
              provider.id == id &&
              provider.canResolve &&
              provider.qualities.contains(quality),
        ),
      );
      if (preferences.isEmpty) _platformQualities.remove(item.id);
      saveQualities = _storageInitialized;
    }
    Future<void>? loadingProviders;
    if (selectedSource?.id == source.id || replacements.length > 1) {
      loadingProviders = _dataChanged();
    }
    if (!_disposed) notifyListeners();
    if (saveQualities) {
      await storage.savePlatformQualities(_platformQualities);
    }
    await _saveSources();
    if (loadingProviders != null) await loadingProviders;
    if (!_disposed) notifyListeners();
    return true;
  }

  Future<void> removeSource(MusicSource source) async {
    if (!sources.contains(source)) throw const FormatException('插件已变化，请重试');
    _checkAdapterUse(source);
    final wasSelected = selectedSource?.id == source.id;
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/plugins/${source.id}.js');
    if (await file.exists()) await file.delete();
    sources = sources.where((item) => item.id != source.id).toList();
    _disabledSources.remove(source.id);
    _platformQualities.remove(source.id);
    _selectedProviders.remove(source.id);
    Future<void>? loadingProviders;
    if (wasSelected) {
      _selectedSourceId = selectedSource?.id;
      loadingProviders = _dataChanged();
    }
    if (!_disposed) notifyListeners();
    await _saveSources();
    if (_storageInitialized) {
      await Future.wait([
        storage.savePlatformQualities(_platformQualities),
        storage.saveSelectedProviders(_selectedProviders),
      ]);
    }
    if (wasSelected) {
      await Future.wait([_saveSelectedSource(), ?loadingProviders]);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _saveSources() => _storageInitialized
      ? storage.saveSources(
          sources
              .map(
                (s) => jsonEncode({
                  ...s.toJson(),
                  if (_disabledSources.contains(s.id)) 'disabled': true,
                }),
              )
              .toList(),
        )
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
        await Future.wait([
          for (var i = 0; i < queue.length; i++)
            if (_localDownloads[_songKey(queue[i])] case final task?)
              () async {
                final cover = await downloads.coverFor(task);
                if (!_disposed && i < queue.length) {
                  queue[i] = queue[i].withCover(cover?.uri.toString());
                }
              }(),
        ]);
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
        _queuePlaylist = PlaylistEntry.fromPlugin(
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
      if (_playlistSession)
        'normalSongs': LocalPlaylist(
          id: 'normal',
          name: '',
          songs: _normalQueue,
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
    if (song.sourceId != null &&
        localDownloads?[_songKey(song)] == null &&
        !canPlaySong(song)) {
      AppErrors.report(
        FormatException(enabledSources.isEmpty ? '播放插件未配置' : '当前音源无法播放这首歌曲'),
      );
      return;
    }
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
          queueLoadError = failure is PluginException ? '' : '加载更多歌曲失败，请重试';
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
      unawaited(
        _recordPlay(
          current!,
          recordRecent: false,
          incrementCount: true,
        ).catchError((Object _) {}),
      );
      return;
    }
    if (automatic && playbackMode == PlaybackMode.repeatOne) {
      await player.seek(Duration.zero);
      unawaited(player.play());
      unawaited(
        _recordPlay(
          current!,
          recordRecent: false,
          incrementCount: true,
        ).catchError((Object _) {}),
      );
      return;
    }
    if (_detachedCurrent && navigationIndex < 0) {
      if (queue.isNotEmpty) await playQueueIndex(0);
      return;
    }
    if (navigationIndex >= queue.length - 1 && queueCursor != null) {
      if (automatic) _waitingForNext = true;
      if (!automatic) return _queueManualPageSkips();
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
    final song = queue[index];
    if (song.sourceId != null &&
        !_localDownloads.containsKey(_songKey(song)) &&
        !canPlaySong(song)) {
      AppErrors.report(
        FormatException(enabledSources.isEmpty ? '播放插件未配置' : '当前音源无法播放这首歌曲'),
      );
      return;
    }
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
    int playbackAttempt = 1,
    bool preserveQualityAttempts = false,
    bool preservePlatformAttempts = false,
    MusicSource? playbackSource,
  }) async {
    if (!preserveQualityAttempts && !preservePlatformAttempts) {
      _attemptedDirectSources.clear();
      _attemptedPlatforms.clear();
      _platformFallbackOriginal = song;
      if (requestedQuality == null ||
          _matchedPlaybackOriginal == null ||
          !sameSong(_matchedPlaybackOriginal!, song)) {
        _matchedPlaybackOriginal = null;
        _matchedPlaybackSong = null;
        _matchedPlaybackSourceId = null;
      }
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
    final resolvedDirectSource =
        (song.isLocalAudio ||
            song.url != null ||
            _localDownloads.containsKey(_songKey(song)))
        ? null
        : (playbackSource ?? _playbackSourceFor(song));
    _playbackAttempt = playbackAttempt;
    _retryRemoteAudio = false;
    _qualityStartPlaying = startPlaying;
    _loadingPlaybackPosition = position ?? Duration.zero;
    final generation = ++_playGeneration;
    _cancelPlayRequest();
    final cancellation = PluginCancellationToken();
    _playCancellation = cancellation;
    final previousSong = current;
    final changedSong = previousSong == null || !sameSong(previousSong, song);
    _activePlaybackSong = resolvedDirectSource == null ? null : song;
    _activePlaybackSource = resolvedDirectSource;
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
      // Reloading the same song can still switch plugins, quality or URL.
      // The old player must release its source before opening the new one.
      stop: previousSong != null,
    );
    if (changedSong && song.isLocalAudio) {
      // Local metadata is requested once, after the file loads.
      ++_lyricsGeneration;
      lyrics = [];
      lyricsError = null;
      lyricsLoading = false;
    } else if (changedSong &&
        (resolvedDirectSource != null ||
            song.url != null ||
            _localDownloads.containsKey(_songKey(song)))) {
      unawaited(loadLyrics());
    }
    AudioSource? attemptedCachedSource;
    try {
      if (interruptedLoad != null) {
        await interruptedLoad;
        if (generation != _playGeneration || _disposed) return;
      }
      var address = song.url;
      File? cacheFile;
      var headers = <String, String>{};
      PluginStreamServer? streamServer;
      final localTask = _localDownloads[_songKey(song)];
      File? localFile;
      if (song.isLocalAudio) {
        localFile = await importedFile(song.id);
        if (!await localFile.exists()) {
          throw const FormatException('本地歌曲不存在，请重新导入');
        }
        if (generation != _playGeneration || _disposed) return;
      } else if (localTask != null) {
        localFile = await downloads.fileFor(localTask);
        if (generation != _playGeneration || _disposed) return;
        if (localFile == null) {
          await downloads.verifyFile(localTask);
          throw const FormatException('本地文件不存在，请重新下载');
        }
        _currentQuality = localTask.quality;
      }
      if (localFile == null && address == null) {
        final source = resolvedDirectSource;
        if (source == null || song.id.isEmpty || song.source.isEmpty) {
          throw FormatException(
            enabledSources.isEmpty ? '播放插件未配置' : '当前音源无法播放这首歌曲',
          );
        }
        final provider = _platform(source, song.source);
        if (provider == null || !provider.canResolve) {
          throw const FormatException('当前音源无法播放这首歌曲');
        }
        var resolutionSong = song;
        if (!_sameOriginPlugin(song, source)) {
          final existing = _matchedPlaybackSong;
          if (existing != null &&
              _matchedPlaybackOriginal != null &&
              sameSong(_matchedPlaybackOriginal!, song) &&
              _matchedPlaybackSourceId == source.id) {
            resolutionSong = existing;
          } else {
            if (song.title.trim().isEmpty || song.artist.trim().isEmpty) {
              throw const _ForeignSongMatchException('歌曲信息不足，无法在当前音源中匹配');
            }
            final candidate = _fallbackSearchCandidates()
                .where(
                  (item) =>
                      item.source.id == source.id &&
                      item.provider.id == song.source,
                )
                .firstOrNull;
            if (candidate == null) {
              throw const _ForeignSongMatchException('当前音源暂时无法搜索匹配歌曲');
            }
            Map<String, dynamic> page;
            try {
              final searchScript = await _pluginScript(
                candidate.searchSourceId,
              );
              if (generation != _playGeneration || _disposed) return;
              page = await runtime.search(
                script: searchScript,
                providerId: candidate.provider.id,
                query: '${song.title} ${song.artist}',
                type: candidate.searchType,
                silent: true,
                cancellationToken: cancellation,
              );
            } catch (_) {
              if (generation != _playGeneration || _disposed) return;
              throw const _ForeignSongMatchException('搜索匹配歌曲失败，请检查音源或网络后重试');
            }
            if (generation != _playGeneration || _disposed) return;
            if (!enabledSources.any((item) => item.id == source.id)) {
              throw const _ForeignSongMatchException('音源已切换，请重新播放');
            }
            String titleKey(String value) =>
                value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
            String artistKey(String value) => value
                .trim()
                .toLowerCase()
                .replaceAll(RegExp(r'[\s、,，/&]+'), '');
            List<Song> matches;
            try {
              matches = _pluginItems(page)
                  .map(
                    (item) => Song.fromPlugin(
                      item,
                      sourceId: source.id,
                      fromData: candidate.searchSourceId != source.id,
                    ),
                  )
                  .where(
                    (item) =>
                        item.id.isNotEmpty &&
                        item.source == song.source &&
                        titleKey(item.title) == titleKey(song.title) &&
                        artistKey(item.artist) == artistKey(song.artist) &&
                        (song.duration == null ||
                            item.duration == null ||
                            (song.duration! - item.duration!).abs() <=
                                const Duration(seconds: 10)) &&
                        (!_requiresQualityMatch(item, provider) ||
                            _qualitiesForSong(
                              item,
                              source,
                              provider,
                            ).isNotEmpty),
                  )
                  .toList();
            } catch (_) {
              throw const _ForeignSongMatchException('音源返回的搜索结果无效，请重试');
            }
            if (matches.isEmpty) {
              throw const _ForeignSongMatchException('当前音源未找到匹配的歌曲');
            }
            // IDs from different plugins are opaque; never use them to choose
            // between multiple recordings with the same title and artist.
            if (matches.length != 1) {
              throw const _ForeignSongMatchException('当前音源找到多个同名歌曲，请重新搜索选择');
            }
            resolutionSong = matches.single;
            _matchedPlaybackOriginal = song;
            _matchedPlaybackSong = resolutionSong;
            _matchedPlaybackSourceId = source.id;
          }
        }
        _activePlaybackSong = song;
        _activePlaybackSource = source;
        if (_platformFallbackOriginal != null &&
            sameSong(_platformFallbackOriginal!, song)) {
          _attemptedDirectSources.add(source.id);
        }
        _songQualities = _qualitiesForSong(resolutionSong, source, provider);
        if (_requiresQualityMatch(resolutionSong, provider) &&
            _songQualities.isEmpty) {
          throw const FormatException('该音源与歌曲没有匹配的音质');
        }
        final preferred =
            requestedQuality ?? qualityForPlatform(source, provider);
        final quality = _initialSongQuality(
          preferred,
          provider,
          _songQualities,
        );
        _qualityAnchor ??= quality;
        _currentQuality = quality;
        if (quality != null) _attemptedQualities.add(quality);
        notifyListeners();
        try {
          cacheFile = await audioCache.fileFor([
            source.id,
            resolutionSong.source,
            resolutionSong.id,
            quality,
          ]);
        } catch (_) {
          // Playback remains available if the cache directory is unavailable.
        }
        if (generation != _playGeneration || _disposed) return;
        final cached = cacheFile != null && await cacheFile.exists();
        if (!cached) {
          final script = await _pluginScript(source.id);
          if (generation != _playGeneration || _disposed) return;

          final availableQualities = List<String>.of(_songQualities);
          final inputs = _resolveInputsFor(resolutionSong, source);
          final identifiers = Map<String, String>.of(inputs.identifiers);
          final timer = Stopwatch()..start();
          Map<String, dynamic>? result;
          try {
            result = await runtime.resolve(
              silent: true,
              script: script,
              providerId: song.source,
              id: inputs.id,
              identifiers: identifiers,
              quality: quality,
              cancellationToken: cancellation,
            );
          } finally {
            timer.stop();
            String safeId(String value) =>
                RegExp(r'^[a-zA-Z0-9_.-]{1,80}$').hasMatch(value)
                ? value
                : '[无效标识]';
            String qualityList(Iterable<String> values) =>
                values.map(safeId).join(',');
            String fingerprint(String value) =>
                sha256.convert(utf8.encode(value)).toString().substring(0, 16);
            String resourceId(String value) =>
                RegExp(r'^[a-zA-Z0-9_.-]{1,80}$').hasMatch(value)
                ? value
                : 'sha256:${fingerprint(value)}';
            const publicIdentifierKeys = {
              'id',
              'songId',
              'songMid',
              'songmid',
              'mediaMid',
              'mediaId',
              'hash',
            };
            String identifierEntry(MapEntry<String, String> entry) {
              final key = entry.key;
              final safeKey =
                  RegExp(r'^[a-zA-Z0-9_.-]{1,40}$').hasMatch(key) &&
                  !RegExp(
                    r'token|secret|password|cookie|auth|key',
                    caseSensitive: false,
                  ).hasMatch(key);
              final label = safeKey ? key : '字段摘要:${fingerprint(key)}';
              final value = publicIdentifierKeys.contains(key)
                  ? resourceId(entry.value)
                  : 'sha256:${fingerprint(entry.value)}';
              return '$label=$value';
            }

            String songIdForLog(String value) {
              if (value.length <= 4096 && value.trimLeft().startsWith('[')) {
                try {
                  final decoded = jsonDecode(value);
                  if (decoded is List &&
                      decoded.length == 2 &&
                      decoded.first is String &&
                      decoded.last is Map) {
                    final fields = decoded.last as Map;
                    if (fields.length <= 32 &&
                        fields.entries.every(
                          (entry) =>
                              entry.key is String &&
                              publicIdentifierKeys.contains(entry.key) &&
                              (entry.value is String || entry.value is num),
                        )) {
                      return jsonEncode([
                        resourceId(decoded.first as String),
                        {
                          for (final entry in fields.entries)
                            entry.key as String: resourceId('${entry.value}'),
                        },
                      ]);
                    }
                  }
                } catch (_) {}
              }
              return resourceId(value);
            }

            final identifierEntries = identifiers.entries
                .take(32)
                .map(identifierEntry);
            final attempts = cancellation.resolveAttempts;
            DiagnosticLog.instance.record(
              '播放地址解析',
              cancellation.isCancelled
                  ? '已取消'
                  : result == null
                  ? '调用失败'
                  : result['ok'] == true
                  ? '成功'
                  : '插件返回失败',
              context:
                  '歌曲: ${song.title} / ${song.artist}; 平台: ${safeId(song.source)}\n'
                  '歌曲 ID: ${songIdForLog(song.id)}; 资源标识: [${identifierEntries.join(', ')}]${identifiers.length > 32 ? '（仅显示前 32 项）' : ''}\n'
                  '解析使用的 ID: ${songIdForLog(inputs.id)}\n'
                  '播放插件: ${safeId(source.pluginId)}; 版本: ${safeId(source.version)}; 实例: ${safeId(source.id)}\n'
                  '歌曲来源实例: ${song.sourceId == null ? '无' : safeId(song.sourceId!)}; 来源插件: ${song.sourcePluginId == null ? '未知' : safeId(song.sourcePluginId!)}\n'
                  '平台数据音质: [${qualityList(song.dataQualities)}]; 歌曲插件音质: [${qualityList(song.qualities)}]\n'
                  '播放插件音质: [${qualityList(provider.qualities)}]; 当前可选: [${qualityList(availableQualities)}]; 请求音质: ${quality == null ? '默认' : safeId(quality)}\n'
                  '耗时: ${timer.elapsedMilliseconds} ms; 尝试: ${attempts?.current ?? '未知'}; 过程: ${attempts?.diagnostics.join(' | ') ?? '未提供'}',
            );
          }
          if (generation != _playGeneration || _disposed) return;
          if (!enabledSources.any((item) => item.id == source.id)) {
            throw const FormatException('音源已被删除，请重新搜索');
          }
          if (result['ok'] != true) {
            final fault = result['error'];
            final code = fault is Map ? fault['code'] : null;
            throw PluginException(switch (code) {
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
          final stream = result['stream'] as Map<String, dynamic>?;
          if (stream != null && address != null) {
            streamServer = await _openPluginStream(
              script,
              song.source,
              Uri.parse(address),
              headers,
              stream,
              cancellationToken: cancellation,
            );
            if (generation != _playGeneration || _disposed) {
              streamServer.close();
              return;
            }
            _pluginStreamServer = streamServer;
            address = streamServer.uri.toString();
            headers = {};
            if (cacheFile != null) streamServer.cacheTo(cacheFile);
          }
        }
      } else if (localFile == null) {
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
          !cached &&
          (url == null ||
              (url.scheme != 'https' && url.scheme != 'http') ||
              url.host.isEmpty ||
              url.userInfo.isNotEmpty)) {
        throw const FormatException('音源没有返回有效的 HTTP 或 HTTPS 播放地址');
      }
      if (generation != _playGeneration || _disposed) return;
      if (Platform.isWindows &&
          streamServer == null &&
          cacheFile != null &&
          !cached) {
        streamServer = await PluginStreamServer.tryDirect(url!, headers);
        if (generation != _playGeneration || _disposed) {
          streamServer?.close();
          return;
        }
        streamServer?.cacheTo(cacheFile);
        _pluginStreamServer = streamServer;
      }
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
        } else if (streamServer != null) {
          // Avoid AVFoundation's extra tail probe on fresh FLAC starts.
          final freshFlac =
              streamServer.source.contentType == 'audio/flac' &&
              (position == null || position == Duration.zero);
          audioSource = needsPreciseDarwinTiming && !freshFlac
              ? _preciseDarwinSource(streamServer.uri, tag: tag)
              : AudioSource.uri(streamServer.uri, tag: tag);
        } else if (Platform.isWindows && !cached) {
          // just_audio 0.10.6 renames its .part cache before closing the write
          // stream. Windows rejects that rename, so stream directly instead.
          audioSource = AudioSource.uri(
            url!,
            headers: headers.isEmpty ? null : headers,
            tag: tag,
          );
        } else if (cacheFile != null) {
          final cacheUri = url ?? Uri.parse('https://cache.invalid/');
          if (Platform.isIOS ||
              Platform.isWindows ||
              (Platform.isMacOS && preciseTiming)) {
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
        _retryRemoteAudio =
            localFile == null && !cached && streamServer == null;
        final loadingPlayer = player;
        try {
          _openingAudioSource = true;
          await loadingPlayer
              .setAudioSource(audioSource, initialPosition: position)
              .timeout(
                streamServer == null
                    ? sourceLoadTimeout
                    : sourceLoadTimeout * maxRequestAttempts,
              );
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
          _openingAudioSource = false;
          _loadingSourceGeneration = null;
        }
      }
      if (generation != _playGeneration || _disposed) return;
      _loadedCachedSource = attemptedCachedSource;
      audioCache.retainPlaybackSource(attemptedCachedSource);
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
              unavailable: qualityName(song, unavailable),
              selected: qualityName(song, selected),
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
      unawaited(
        _recordPlay(
          song,
          recordRecent: true,
          incrementCount: startPlaying && position == null,
        ).catchError((Object _) {}),
      );
    } catch (error, stack) {
      if (generation != _playGeneration || _disposed) return;
      if (error is! AudioCacheInvalidated &&
          error is! PluginOperationCancelled) {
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
      if (error is! _ForeignSongMatchException &&
          (error is AudioCacheInvalidated ||
              (_retryRemoteAudio &&
                  playbackAttempt < maxPlaybackAttempts &&
                  (error is PlayerException || isRequestFailure(error))))) {
        if (error is! AudioCacheInvalidated) {
          await Future<void>.delayed(playbackRetryDelay);
          if (_disposed || generation != _playGeneration) return;
        }
        await _playSong(
          song,
          index,
          position: position,
          requestedQuality: _currentQuality,
          startPlaying: startPlaying,
          playbackAttempt: error is AudioCacheInvalidated
              ? playbackAttempt
              : playbackAttempt + 1,
          preserveQualityAttempts: true,
          preservePlatformAttempts: true,
          playbackSource: _resolvedPlaybackSourceFor(song),
        );
        return;
      }
      if (error is! _ForeignSongMatchException &&
          await _retryNextQuality(
            song,
            index,
            position: position,
            startPlaying: startPlaying,
          )) {
        return;
      }
      if (error is! _ForeignSongMatchException &&
          await _retryNextDirectSource(
            song,
            index,
            position: position,
            startPlaying: startPlaying,
          )) {
        return;
      }
      if (error is! _ForeignSongMatchException &&
          !(_matchedPlaybackOriginal != null &&
              sameSong(_matchedPlaybackOriginal!, song)) &&
          await _retryNextPlatform(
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
      if (error is PluginException) {
        PluginRuntime.report(error);
      } else {
        AppErrors.report(error, fallback: playbackError);
      }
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

  Future<Song?> _matchLocalSong(
    Song local,
    MusicSource source,
    String script,
  ) async {
    final platforms = _browsePlatforms(source);
    final providers = platforms.where(
      (p) => p.canSearch && p.searchTypes.any((type) => type.kind == 'song'),
    );
    final provider =
        providers.where((p) => p.id == selectedProvider).firstOrNull ??
        providers.firstOrNull;
    if (provider == null) return null;
    final filename = local.title.trim().replaceFirst(
      RegExp(r'^\d{1,3}[.、]\s+'),
      '',
    );
    final parts = filename.split(RegExp(r'\s*[-–—]\s*'));
    final qualities = source.qualities.map((q) => q.toLowerCase()).toSet();
    PluginProvider? preferred;
    while (parts.length > 2) {
      final suffix = parts.last.toLowerCase();
      final platform = platforms
          .where((p) => p.id.toLowerCase() == suffix)
          .firstOrNull;
      if (platform == null && !qualities.contains(suffix)) break;
      if (platform != null && providers.contains(platform)) {
        preferred = platform;
      }
      parts.removeLast();
    }
    final query = parts.join(' ').trim();
    if (query.isEmpty) return null;

    Future<Song?> search(PluginProvider provider) async {
      final type = provider.searchTypes
          .firstWhere((t) => t.kind == 'song')
          .type;
      final origin = _catalogOrigin(source, provider.id)!.id;
      final page = await runtime.search(
        script: origin == source.id ? script : await _pluginScript(origin),
        providerId: provider.id == PluginProvider.aggregateId
            ? null
            : provider.id,
        query: query,
        type: type,
        silent: true,
      );
      String normalize(String text) =>
          text.toLowerCase().replaceAll(RegExp(r'[\s_、–—-]+'), '');
      final name = normalize(query);
      for (final item in _pluginItems(page)) {
        final candidate = Song.fromPlugin(
          item,
          sourceId: source.id,
          fromData: isDataSource(origin),
        );
        final title = normalize(candidate.title);
        final artist = normalize(candidate.artist);
        if (candidate.id.isEmpty ||
            title.isEmpty ||
            !platforms.any((p) => p.id == candidate.source)) {
          continue;
        }
        if (name == title ||
            name == '$artist$title' ||
            name == '$title$artist') {
          return candidate;
        }
      }
      return null;
    }

    if (preferred != null && preferred != provider) {
      try {
        final match = await search(preferred);
        if (match != null) return match;
      } on PluginException {
        // 文件名中的平台不可用时，继续尝试当前搜索平台。
      }
      if (_disposed || current != local || browsingSource != source) {
        return null;
      }
    }
    return search(provider);
  }

  Future<void> loadLyrics({bool forceRefresh = false}) async {
    final song = current;
    if (song == null) return;
    final local = song.isLocalAudio;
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
            : parsePluginLyrics(document);
        if (parsed.isEmpty) {
          lyricsError = '暂无歌词';
        } else {
          lyrics = parsed;
        }
        return;
      }
      var target = song;
      String? localScript;
      if (local) {
        final active = browsingSource;
        if (active == null) {
          lyricsError = '暂无歌词';
          return;
        }
        localScript = await _pluginScript(active.id);
        if (generation != _lyricsGeneration || _disposed) return;
        final match = await _matchLocalSong(song, active, localScript);
        if (generation != _lyricsGeneration || _disposed) return;
        if (match == null || browsingSource != active) {
          lyricsError = '暂无歌词';
          return;
        }
        final cover = Uri.tryParse(match.cover ?? '');
        final validCover =
            cover != null &&
            (cover.scheme == 'https' || cover.scheme == 'http') &&
            cover.host.isNotEmpty &&
            cover.userInfo.isEmpty;
        final enriched = song.withCover(
          validCover ? match.cover : song.cover,
          match: match,
        );
        current = enriched;
        if (queueIndex >= 0 &&
            queueIndex < queue.length &&
            sameSong(queue[queueIndex], enriched)) {
          queue[queueIndex] = enriched;
        }
        if (song.cover != enriched.cover) {
          _localAudioSongs = [
            for (final item in _localAudioSongs)
              sameSong(item, enriched) ? item.withCover(enriched.cover) : item,
          ];
          _cloudPlaylists = _cloudPlaylists.map((list) {
            if (!list.songs.any((item) => sameSong(item, enriched))) {
              return list;
            }
            return list.copyWith(
              songs: [
                for (final item in list.songs)
                  sameSong(item, enriched)
                      ? item.withCover(enriched.cover)
                      : item,
              ],
            );
          }).toList();
        }
        notifyListeners();
        target = match;
      }
      final providerId = target.source;
      final source = local
          ? enabledSources
                .where((item) => item.id == target.sourceId)
                .firstOrNull
          : (_resolvedPlaybackSourceFor(target) ??
                enabledSources
                    .where(
                      (item) =>
                          _platform(item, providerId)?.canGetLyrics == true,
                    )
                    .firstOrNull);
      final hasDataLyrics =
          _platform(_catalog?.source, providerId)?.canGetLyrics == true;
      if ((source == null && !hasDataLyrics) ||
          target.id.isEmpty ||
          providerId.isEmpty) {
        lyricsError = !local && source == null && !hasDataLyrics
            ? '未配置歌词来源'
            : '暂无歌词';
        return;
      }
      final key = jsonEncode([source?.id, providerId, target.id]);
      final cached = _lyricsCache[key];
      if (!forceRefresh && cached != null) {
        lyrics = cached;
        return;
      }
      final document = await _songLyrics(
        target,
        source,
        localScript: localScript,
        silent: local,
      );
      if (generation != _lyricsGeneration || _disposed) return;
      if (document == null) {
        lyricsError = local ? '暂无歌词' : '未配置歌词来源';
        return;
      }
      if (source != null &&
          !enabledSources.any((item) => item.id == source.id)) {
        lyricsError = '音源已删除';
        return;
      }
      final parsed = parsePluginLyrics(document);
      if (parsed.isEmpty) {
        lyricsError = '暂无歌词';
      } else {
        lyrics = parsed;
        _lyricsCache[key] = parsed;
        while (_lyricsCache.length > 32) {
          _lyricsCache.remove(_lyricsCache.keys.first);
        }
      }
    } catch (failure) {
      if (generation == _lyricsGeneration && !_disposed) {
        if (local) {
          lyricsError = '暂无歌词';
          return;
        }
        lyricsError = failure is PluginException ? '' : '获取歌词失败，请重试';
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
        unawaited(
          _recordPlay(
            current!,
            recordRecent: false,
            incrementCount: true,
          ).catchError((Object _) {}),
        );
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
    Portal.session.removeListener(_onPortalSessionChanged);
    downloads.removeListener(_downloadsChanged);
    downloads.dispose();
    _cancelSearchRequests();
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
