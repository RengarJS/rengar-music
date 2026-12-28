part of 'music.dart';

PluginProvider? _platform(MusicSource? source, String? id) =>
    id == PluginProvider.aggregateId
    ? source?.aggregate
    : source?.platforms.where((p) => p.id == id).firstOrNull;

bool _canFindSongs(PluginProvider p) =>
    p.canDiscover ||
    (p.canSearch && p.searchTypes.any((t) => t.kind == 'song'));

bool _canUsePlatform(PluginProvider p, Iterable<MusicSource> data) =>
    p.canResolve &&
    (_canFindSongs(p) ||
        data.any(
          (s) => s.platforms.any(
            (extra) => extra.id == p.id && _canFindSongs(extra),
          ),
        ));

String pluginType(List<PluginProvider> platforms) =>
    !platforms.any((p) => p.canResolve)
    ? '数据插件'
    : platforms.every((p) => p.canResolve && _canFindSongs(p)) &&
          platforms.any((p) => p.canSearch) &&
          platforms.any((p) => p.canDiscover) &&
          platforms.any((p) => p.canGetLyrics)
    ? '完整插件'
    : '功能插件';

extension PluginRouting on MusicController {
  Iterable<MusicSource> get dataPlugins =>
      sources.where((s) => s.isData && pluginEnabled(s));
  MusicSource? get browsingSource => selectedSource ?? dataPlugins.firstOrNull;

  MusicSource? dataSource(String id) => sources
      .where((s) => s.id == id && !s.isAdapter && pluginEnabled(s))
      .firstOrNull;

  bool isDataSource(String? id) => sources.any((s) => s.id == id && s.isData);

  String? activationError(MusicSource source, [Iterable<MusicSource>? data]) {
    if (source.isAdapter) return null;
    if (source.adapterId != null && _adapter(source.adapterId) == null) {
      return '请先导入适配器 ${source.adapterId}';
    }
    if (source.isData) {
      return source.platforms.any(
            (p) => p.canSearch || p.canDiscover || p.canGetLyrics,
          )
          ? null
          : '缺少搜索、发现或歌词功能';
    }
    if (source.platforms.any((p) => _canUsePlatform(p, data ?? dataPlugins))) {
      return null;
    }
    return '请启用支持同平台单曲搜索或发现的数据插件';
  }

  void _checkDependencies(MusicSource removed) {
    if (!removed.isData || !pluginEnabled(removed)) return;
    final remaining = dataPlugins.where((s) => s != removed);
    for (final source in enabledSources) {
      if (activationError(source, remaining) != null) {
        throw FormatException('「${source.name}」依赖此插件，请先禁用「${source.name}」');
      }
    }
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
        for (final origin in _origins(source, provider.id)) {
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
          break;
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

  Iterable<PluginProvider> _availablePlatforms(MusicSource active) =>
      active.isData
      ? dataPlugins.expand((s) => s.platforms)
      : active.platforms.where((p) => _canUsePlatform(p, dataPlugins));

  // Aggregate requests omit provider, so every upstream platform must be usable.
  Iterable<MusicSource> _origins(MusicSource active, String? id) sync* {
    final usable = id == PluginProvider.aggregateId
        ? _availablePlatforms(active).map((p) => p.id).toSet()
        : null;
    for (final s in [if (!active.isData) active, ...dataPlugins]) {
      if (usable != null && s.platforms.any((p) => !usable.contains(p.id))) {
        continue;
      }
      if (_platform(s, id) != null) yield s;
    }
  }

  MusicSource? discoverySource(String? provider) {
    final active = browsingSource;
    if (active == null) return null;
    return _origins(
      active,
      provider,
    ).where((s) => _platform(s, provider)!.canDiscover).firstOrNull;
  }

  String _searchOrigin(MusicSource active, String provider, String type) =>
      _origins(active, provider).firstWhere((s) {
        final p = _platform(s, provider)!;
        return p.canSearch && p.searchTypes.any((t) => t.type == type);
      }).id;

  List<PluginProvider> _browsePlatforms(MusicSource active) {
    final ids = {
      PluginProvider.aggregateId,
      ..._availablePlatforms(active).map((p) => p.id),
    };
    final result = <PluginProvider>[];
    for (final id in ids) {
      final entries = _origins(
        active,
        id,
      ).map((s) => _platform(s, id)!).toList();
      if (entries.isEmpty) continue;
      final p = entries.first;
      final types = <String, SearchType>{};
      for (final provider in entries.where((p) => p.canSearch)) {
        for (final type in provider.searchTypes) {
          types.putIfAbsent(type.type, () => type);
        }
      }
      result.add(
        PluginProvider(
          id: id,
          name: p.name,
          capabilities: [
            ...p.capabilities,
            if (!p.canSearch && types.isNotEmpty) 'search',
            if (!p.canDiscover && entries.any((e) => e.canDiscover)) 'discover',
          ],
          searchTypes: types.values.toList(),
          qualities: p.qualities,
          qualityNames: p.qualityNames,
          qualitySourceIds: p.qualitySourceIds,
        ),
      );
    }
    return result;
  }
}
