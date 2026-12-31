part of 'music.dart';

PluginProvider? _platform(MusicSource? source, String? id) =>
    id == PluginProvider.aggregateId
    ? source?.aggregate
    : source?.platforms.where((p) => p.id == id).firstOrNull;

const _catalogFeatures = {
  'search',
  'discover',
  'playlist.list',
  'playlist.detail',
  'rank.detail',
  'lyrics.get',
};

bool _hasCatalogFeatures(PluginProvider p) =>
    p.capabilities.toSet().containsAll(_catalogFeatures) &&
    p.searchTypes.any((t) => t.kind == 'song' && !t.fromSongs);

String pluginType(List<PluginProvider> platforms) =>
    platforms.every(_hasCatalogFeatures) ? '完整插件' : '播放插件';

bool _supportedUserPlugin(MusicSource source) {
  if (source.pluginId == CatalogPlugin.id || source.id == CatalogPlugin.id) {
    return false;
  }
  if (source.isAdapter) {
    return source.platforms.isEmpty && source.adapterId == null;
  }
  final platforms = source.platforms;
  if (platforms.isEmpty || !platforms.every((p) => p.canResolve)) return false;
  if (platforms.every(_hasCatalogFeatures)) return true;
  return source.aggregate == null &&
      platforms.every(
        (p) => p.capabilities.every(
          (name) => name == 'music.resolve' || name == 'audio.transform',
        ),
      );
}

void _validateUserPlugin(PluginManifest manifest, String? adapterId) {
  if (manifest.id == CatalogPlugin.id) {
    throw const FormatException('平台数据由应用自动管理，无需导入');
  }
  final source = MusicController._sourceFromManifest('', manifest, adapterId);
  if (!_supportedUserPlugin(source)) {
    throw const FormatException('仅支持完整插件、纯播放插件或协议适配器，请移除混合声明或补齐全部功能');
  }
}

extension PluginRouting on MusicController {
  MusicSource? get browsingSource => selectedSource ?? _catalog?.source;

  MusicSource? dataSource(String id) => isDataSource(id)
      ? _catalog?.source
      : sources
            .where((s) => s.id == id && !s.isAdapter && pluginEnabled(s))
            .firstOrNull;

  bool isDataSource(String? id) => id == CatalogPlugin.id;

  String? activationError(MusicSource source) {
    if (!_supportedUserPlugin(source)) return '不支持此插件类型';
    if (source.adapterId != null && _adapter(source.adapterId) == null) {
      return '请先导入适配器 ${source.adapterId}';
    }
    return null;
  }

  bool get canSearchCurrentPlatform =>
      searchProviders.any((p) => p.id == selectedProvider);

  bool canPlaySong(Song song) =>
      song.isLocalAudio || canResolveSong(song) || _canFallbackPlaySong(song);

  bool canDownloadSong(Song song) =>
      !song.isLocalAudio &&
      canResolveSong(song) &&
      !downloadQualitiesForSong(song).noMatch;

  List<MusicSource> _directPlaybackSourcesFor(Song song) {
    if (song.isLocalAudio || song.source.isEmpty) return const [];
    final result = <MusicSource>[];
    final seen = <String>{};
    void add(MusicSource? source) {
      if (source == null ||
          !seen.add(source.id) ||
          _platform(source, song.source)?.canResolve != true) {
        return;
      }
      result.add(source);
    }

    if (song.sourceId != null) {
      add(enabledSources.where((s) => s.id == song.sourceId).firstOrNull);
    }
    if (song.sourcePluginId != null) {
      add(
        enabledSources
            .where(
              (s) =>
                  s.pluginId == song.sourcePluginId &&
                  _platform(s, song.source)?.canResolve == true,
            )
            .firstOrNull,
      );
    }
    add(selectedSource);
    for (final source in enabledSources) {
      add(source);
    }
    return result;
  }

  MusicSource? _playbackSourceFor(Song song) =>
      _directPlaybackSourcesFor(song).firstOrNull;

  MusicSource? playbackSourceFor(Song song) => _resolvedPlaybackSourceFor(song);

  bool canResolveSong(Song song) =>
      song.url != null || _playbackSourceFor(song) != null;

  bool _canFallbackPlaySong(Song song) =>
      !song.isLocalAudio &&
      song.url == null &&
      song.title.trim().isNotEmpty &&
      song.artist.trim().isNotEmpty &&
      _fallbackSearchCandidates().isNotEmpty;

  List<
    ({
      MusicSource source,
      PluginProvider provider,
      String searchSourceId,
      String searchType,
    })
  >
  _fallbackSearchCandidates() {
    final ordered = <MusicSource>[
      ?selectedSource,
      for (final source in enabledSources)
        if (source.id != selectedSource?.id) source,
    ];
    final result =
        <
          ({
            MusicSource source,
            PluginProvider provider,
            String searchSourceId,
            String searchType,
          })
        >[];
    for (final source in ordered) {
      for (final provider in source.platforms) {
        if (!provider.canResolve) continue;
        final origin = _catalogOrigin(source, provider.id);
        if (origin != null) {
          final platform = _platform(origin, provider.id)!;
          if (!platform.canSearch) continue;
          final song = platform.searchTypes
              .where((t) => t.kind == 'song')
              .firstOrNull;
          if (song == null) continue;
          result.add((
            source: source,
            provider: provider,
            searchSourceId: origin.id,
            searchType: song.type,
          ));
        }
      }
    }
    return result;
  }

  Song dataSong(Map<String, dynamic> item, String sourceId) {
    final data = isDataSource(sourceId);
    return Song.fromPlugin(
      item,
      fromData: data,
      sourceId: data ? selectedSource?.id ?? sourceId : sourceId,
    );
  }

  // A complete source owns its whole catalog. Playback-only sources expose
  // only matching platforms, never another user plugin's data.
  MusicSource? _catalogOrigin(MusicSource active, String? id) {
    final data = _catalog?.source;
    if (active == data || active.platforms.every(_hasCatalogFeatures)) {
      return _platform(active, id) == null ? null : active;
    }
    if (data == null || _platform(data, id) == null) return null;
    if (id == PluginProvider.aggregateId) {
      return data.platforms.every(
            (p) => _platform(active, p.id)?.canResolve == true,
          )
          ? data
          : null;
    }
    return _platform(active, id)?.canResolve == true ? data : null;
  }

  MusicSource? discoverySource(String? provider) {
    final active = browsingSource;
    if (active == null) return null;
    final origin = _catalogOrigin(active, provider);
    return _platform(origin, provider)?.canDiscover == true ? origin : null;
  }

  List<PluginProvider> _browsePlatforms(MusicSource active) {
    final result = <PluginProvider>[];
    for (final id in [
      PluginProvider.aggregateId,
      ...active.platforms.map((p) => p.id),
    ]) {
      final origin = _catalogOrigin(active, id);
      final data = _platform(origin, id);
      if (data == null) continue;
      final playback = _platform(active, id);
      if (origin == active || playback == null) {
        result.add(data);
      } else {
        result.add(
          PluginProvider(
            id: id,
            name: playback.name,
            capabilities: [...playback.capabilities, ...data.capabilities],
            searchTypes: data.searchTypes,
            qualities: playback.qualities,
            qualityNames: playback.qualityNames,
            qualitySourceIds: playback.qualitySourceIds,
          ),
        );
      }
    }
    return result;
  }
}
