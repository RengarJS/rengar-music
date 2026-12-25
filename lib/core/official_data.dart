part of 'music.dart';

const officialDataId = 'rengar.official.data';

PluginProvider? _platform(MusicSource? source, String? id) =>
    id == PluginProvider.aggregateId
    ? source?.aggregate
    : source?.platforms.where((p) => p.id == id).firstOrNull;

bool _canFindSongs(PluginProvider p) =>
    p.canDiscover ||
    (p.canSearch && p.searchTypes.any((t) => t.kind == 'song'));

bool _canUsePlatform(PluginProvider p, MusicSource? data) {
  final extra = _platform(data, p.id);
  return p.canResolve &&
      (_canFindSongs(p) || (extra != null && _canFindSongs(extra)));
}

String pluginType(List<PluginProvider> platforms) =>
    platforms.isNotEmpty &&
        platforms.every((p) => p.canResolve && _canFindSongs(p)) &&
        platforms.any((p) => p.canSearch) &&
        platforms.any((p) => p.canDiscover) &&
        platforms.any((p) => p.canGetLyrics)
    ? '完整插件'
    : '功能插件';

String? _activationError(MusicSource source, MusicSource? data) {
  if (source.pluginId == officialDataId) {
    return source.platforms.any(
          (p) => p.canSearch || p.canDiscover || p.canGetLyrics,
        )
        ? null
        : '缺少搜索、发现或歌词功能';
  }
  if (source.platforms.isEmpty) return '未声明平台';
  if (source.platforms.any((p) => _canUsePlatform(p, data))) return null;
  for (final p in source.platforms) {
    if (!p.canResolve) return '${p.name}缺少播放功能';
    if (_canFindSongs(p)) continue;
    final extra = _platform(data, p.id);
    if (extra == null || !_canFindSongs(extra)) {
      return data == null
          ? '${p.name}缺少单曲搜索或发现，请先启用支持该平台的官方数据插件'
          : '${p.name}缺少单曲搜索或发现，当前官方数据插件不支持该平台';
    }
  }
  return null;
}

extension OfficialData on MusicController {
  MusicSource? get officialData => _officialData;
  MusicSource? get enabledData => _dataEnabled ? _officialData : null;
  MusicSource? get browsingSource => selectedSource ?? enabledData;

  MusicSource? dataSource(String id) => id == officialDataId
      ? enabledData
      : enabledSources.where((s) => s.id == id).firstOrNull;

  String? activationError(MusicSource source) =>
      _activationError(source, enabledData);

  void _checkDependencies(MusicSource? data) {
    for (final source in enabledSources) {
      if (_activationError(source, data) != null &&
          activationError(source) == null) {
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

    if (song.sourceId != null && song.sourceId != officialDataId) {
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
    final data = enabledData;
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
        final ownSongType = provider.canSearch
            ? provider.searchTypes
                  .where((t) => t.kind == 'song')
                  .firstOrNull
                  ?.type
            : null;
        if (ownSongType != null) {
          result.add((
            source: source,
            provider: provider,
            searchSourceId: source.id,
            searchType: ownSongType,
          ));
          continue;
        }
        final extra = _platform(data, provider.id);
        final dataSongType = extra != null && extra.canSearch
            ? extra.searchTypes
                  .where((t) => t.kind == 'song')
                  .firstOrNull
                  ?.type
            : null;
        if (dataSongType != null) {
          result.add((
            source: source,
            provider: provider,
            searchSourceId: officialDataId,
            searchType: dataSongType,
          ));
        }
      }
    }
    return result;
  }

  MusicSource? discoverySource(String? provider) =>
      _platform(selectedSource, provider)?.canDiscover == true
      ? selectedSource
      : enabledData ?? selectedSource;

  Song dataSong(Map<String, dynamic> item, String sourceId) {
    final playback = sourceId == officialDataId ? selectedSource : null;
    return Song.fromPlugin(
      item,
      official: sourceId == officialDataId,
      sourceId: playback?.id ?? sourceId,
    );
  }

  List<PluginProvider> _browsePlatforms(MusicSource active) {
    final data = enabledData;
    if (active == data) return [?active.aggregate, ...active.platforms];
    final platforms = active.platforms
        .where((p) => _canUsePlatform(p, data))
        .toList();
    final base = [
      if (platforms.length == active.platforms.length) ?active.aggregate,
      ...platforms,
    ];
    if (data == null) return base;
    // Aggregate requests omit provider, so they cannot restrict the upstream platforms.
    final aggregateSafe = data.platforms.every(
      (p) => platforms.any((platform) => platform.id == p.id),
    );
    if (aggregateSafe && active.aggregate == null && data.aggregate != null) {
      base.insert(0, data.aggregate!);
    }
    return base.map((p) {
      if (p.id == PluginProvider.aggregateId && !aggregateSafe) return p;
      final extra = _platform(data, p.id);
      if (extra == null) return p;
      final types = {
        if (p.canSearch)
          for (final t in p.searchTypes) t.type: t,
      };
      if (extra.canSearch) {
        for (final t in extra.searchTypes) {
          types.putIfAbsent(t.type, () => t);
        }
      }
      return PluginProvider(
        id: p.id,
        name: p.name,
        capabilities: [
          ...p.capabilities,
          if (!p.canSearch && extra.canSearch) 'search',
          if (!p.canDiscover && extra.canDiscover) 'discover',
        ],
        searchTypes: types.values.toList(),
        qualities: p.qualities,
        qualityNames: p.qualityNames,
        qualitySourceIds: p.qualitySourceIds,
      );
    }).toList();
  }

  Future<File> _dataFile(bool enabled) async {
    final dir = await getApplicationSupportDirectory();
    return File(
      '${dir.path}/plugins/$officialDataId.${enabled ? "js" : "disabled"}',
    );
  }

  Future<MusicSource> _checkData(List<int> bytes) async {
    final (_, manifest) = await _inspectSource(bytes);
    return _validateData(manifest);
  }

  MusicSource _validateData(PluginManifest manifest) {
    if (manifest.id != officialDataId ||
        manifest.providers.any(
          (p) => p.capabilities.any(
            (c) => !const {
              'search',
              'discover',
              'playlist.list',
              'playlist.detail',
              'rank.detail',
              'lyrics.get',
            }.contains(c),
          ),
        )) {
      throw const FormatException('官方数据插件标识或能力不符合要求');
    }
    if (compareSourceVersions(manifest.version, manifest.version) == null) {
      throw const FormatException('官方数据插件版本无效');
    }
    return _sourceFromManifest(officialDataId, manifest);
  }

  Future<void> _restoreData() async {
    try {
      for (final enabled in [true, false]) {
        final file = await _dataFile(enabled);
        if (!await file.exists()) continue;
        _officialData = await _checkData(await file.readAsBytes());
        _dataEnabled = enabled;
        if (enabled && activationError(_officialData!) != null) {
          await enableData(false);
        }
        return;
      }
    } catch (error, stack) {
      DiagnosticLog.instance.record('读取官方数据插件失败', error, stack: stack);
    }
  }

  Future<SourceImportResult> _importData(
    List<int> bytes,
    PluginManifest manifest,
    Future<bool> Function(PluginManifest, MusicSource?) confirm,
  ) async {
    final next = _validateData(manifest);
    final current = _officialData;
    if (current != null &&
        compareSourceVersions(next.version, current.version) == 0) {
      return SourceImportResult.sameVersion;
    }
    final saved = await _saveData(
      bytes,
      next,
      current,
      () => confirm(manifest, current),
    );
    if (!saved) return SourceImportResult.cancelled;
    return current == null
        ? SourceImportResult.imported
        : SourceImportResult.replaced;
  }

  Future<SourceUpdateResult> updateData({
    required Future<bool> Function(PluginManifest next) confirm,
  }) async {
    final current = _officialData;
    if (current == null) throw const FormatException('请先导入官方数据插件');
    final script = await (await _dataFile(_dataEnabled)).readAsString();
    final url = await PluginEngine.inspectUpdateUrl(script);
    if (url == null) throw const FormatException('该数据插件未提供在线更新');
    final bytes = await downloadSource(url.toString());
    final (_, manifest) = await _inspectSource(bytes);
    final next = _validateData(manifest);
    if (_disposed || current != _officialData) {
      return SourceUpdateResult.cancelled;
    }
    if (compareSourceVersions(next.version, current.version)! <= 0) {
      return SourceUpdateResult.upToDate;
    }
    final saved = await _saveData(
      bytes,
      next,
      current,
      () => confirm(manifest),
    );
    return saved ? SourceUpdateResult.updated : SourceUpdateResult.cancelled;
  }

  Future<bool> _saveData(
    List<int> bytes,
    MusicSource next,
    MusicSource? current,
    Future<bool> Function() confirm,
  ) async {
    final wasEnabled = _dataEnabled;
    final enabled = current == null
        ? activationError(next) == null
        : _dataEnabled;
    if (_disposed || !await confirm()) return false;
    if (_disposed || current != _officialData || wasEnabled != _dataEnabled) {
      throw const FormatException('插件状态已变化，请重试');
    }
    final file = await _dataFile(enabled);
    await file.parent.create(recursive: true);
    final temp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temp.writeAsBytes(bytes, flush: true);
      if (_disposed || current != _officialData || wasEnabled != _dataEnabled) {
        throw const FormatException('插件状态已变化，请重试');
      }
      if (enabled) {
        final error = activationError(next);
        if (error != null) throw FormatException(error);
        _checkDependencies(next);
      }
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    _officialData = next;
    _dataEnabled = enabled;
    await _dataChanged();
    return true;
  }

  Future<void> enableData(bool enabled) async {
    if (_officialData == null || enabled == _dataEnabled) return;
    if (!enabled) _checkDependencies(null);
    final error = activationError(_officialData!);
    if (enabled && error != null) throw FormatException(error);
    await (await _dataFile(_dataEnabled))
        .rename((await _dataFile(enabled)).path);
    _dataEnabled = enabled;
    await _dataChanged();
  }

  Future<void> uninstallData() async {
    if (_officialData == null) return;
    if (_dataEnabled) _checkDependencies(null);
    await (await _dataFile(_dataEnabled)).delete();
    _officialData = null;
    _dataEnabled = false;
    _selectedProviders.remove(officialDataId);
    await _dataChanged();
    if (_storageInitialized) {
      await storage.saveSelectedProviders(_selectedProviders);
    }
  }
}
