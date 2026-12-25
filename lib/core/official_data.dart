part of 'music.dart';

const officialDataId = 'rengar.official.data';

PluginProvider? _platform(MusicSource? source, String? id) =>
    id == PluginProvider.aggregateId
    ? source?.aggregate
    : source?.platforms.where((p) => p.id == id).firstOrNull;

extension OfficialData on MusicController {
  MusicSource? get officialData => _officialData;
  MusicSource? get enabledData => _dataEnabled ? _officialData : null;
  MusicSource? get browsingSource => selectedSource ?? enabledData;

  MusicSource? dataSource(String id) => id == officialDataId
      ? enabledData
      : sources.where((s) => s.id == id).firstOrNull;

  MusicSource? discoverySource(String? provider) =>
      _platform(selectedSource, provider)?.canDiscover == true
      ? selectedSource
      : enabledData ?? selectedSource;

  Song dataSong(Map<String, dynamic> item, String sourceId) {
    final playback = sourceId == officialDataId ? selectedSource : null;
    return Song.fromPlugin(
      playback == null ? item : {...item, 'qualities': []},
      sourceId: playback?.id ?? sourceId,
    );
  }

  List<PluginProvider> _browsePlatforms(MusicSource active) {
    final data = enabledData;
    final base = [?active.aggregate, ...active.platforms];
    if (data == null || active == data) return base;
    // Aggregate requests omit provider, so they cannot restrict the upstream platforms.
    final aggregateSafe = data.platforms.every(
      (p) => _platform(active, p.id) != null,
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
        return;
      }
    } catch (error, stack) {
      DiagnosticLog.instance.record('读取官方数据插件失败', error, stack: stack);
    }
  }

  Future<String> installData(
    Future<bool> Function(MusicSource) confirmUpdate,
  ) async {
    if (officialDataUrl.isEmpty) {
      throw const FormatException('当前版本尚未配置官方数据插件下载地址');
    }
    final current = _officialData;
    final bytes = await downloadSource(officialDataUrl, allowRedirects: false);
    final next = await _checkData(bytes);
    if (current != null) {
      if (compareSourceVersions(next.version, current.version)! <= 0) {
        return '已是最新版本';
      }
      if (_disposed || !await confirmUpdate(next)) return '已取消更新';
    }
    final enabled = current == null || _dataEnabled;
    final file = await _dataFile(enabled);
    await file.parent.create(recursive: true);
    final temp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temp.writeAsBytes(bytes, flush: true);
      if (_disposed ||
          current != _officialData ||
          (current != null && enabled != _dataEnabled)) {
        throw const FormatException('插件状态已变化，请重试');
      }
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    _officialData = next;
    _dataEnabled = enabled;
    await _dataChanged();
    return current == null ? '安装成功' : '更新成功';
  }

  Future<void> enableData(bool enabled) async {
    if (_officialData == null || enabled == _dataEnabled) return;
    await (await _dataFile(_dataEnabled))
        .rename((await _dataFile(enabled)).path);
    _dataEnabled = enabled;
    await _dataChanged();
  }

  Future<void> uninstallData() async {
    if (_officialData == null) return;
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
