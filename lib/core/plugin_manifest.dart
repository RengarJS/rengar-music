Uri pluginUrl(Object? value) {
  final uri = value is String ? Uri.tryParse(value) : null;
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      !(uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              const ['127.0.0.1', 'localhost', '::1'].contains(uri.host)))) {
    throw const FormatException('插件地址须使用 HTTPS 或本机调试地址');
  }
  return uri;
}

class PluginManifest {
  PluginManifest._(
    this.id,
    this.name,
    this.version,
    this.author,
    this.updateUrl,
    this.providers,
    this.aggregate,
    this.isAdapter,
  );
  final String id, name, version, author;
  final bool isAdapter;
  final Uri? updateUrl;
  final List<PluginProvider> providers;
  final PluginProvider? aggregate;

  factory PluginManifest.fromJson(Object? data) {
    if (data is! Map || data['apiVersion'] is! int || data['apiVersion'] != 1) {
      throw const FormatException('请导入 Rengar Music v1 JS 插件');
    }
    String field(Object? value) {
      if (value is! String || value.trim().isEmpty) {
        throw const FormatException('插件字段缺失或为空');
      }
      return value.trim();
    }

    String id(Object? value) {
      final key = field(value);
      if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$').hasMatch(key)) {
        throw const FormatException('插件或平台标识无效');
      }
      return key;
    }

    List<String> strings(Object? value) {
      if (value is! List) throw const FormatException('插件能力或音质列表无效');
      return value.map(field).toSet().toList();
    }

    final adapter = data['kind'] == 'adapter';
    if (adapter &&
        (data.containsKey('providers') || data.containsKey('aggregate'))) {
      throw const FormatException('适配器不能声明音源平台');
    }
    final entries = adapter ? const [] : data['providers'];
    if (entries is! List || (!adapter && entries.isEmpty)) {
      throw const FormatException('插件未声明平台');
    }
    final providers = <PluginProvider>[];
    final ids = <String>{};
    for (final entry in entries) {
      if (entry is! Map || !ids.add(id(entry['id']))) {
        throw const FormatException('平台无效或标识重复');
      }
      final actions = strings(entry['capabilities']);
      if (actions.isEmpty ||
          !actions.every(PluginProvider.methods.containsKey)) {
        throw const FormatException('未声明有效的平台能力');
      }
      final qualities = entry['qualities'] ?? [];
      if (qualities is! List) throw const FormatException('音质列表无效');
      final qualityNames = <String, String>{};
      final qualitySourceIds = <String, String>{};
      for (final quality in qualities) {
        if (quality is! Map) throw const FormatException('音质声明无效');
        final key = field(quality['id']);
        if (qualityNames.containsKey(key)) {
          throw const FormatException('音质标识重复');
        }
        qualityNames[key] = field(quality['name']);
        if (quality.containsKey('sourceId')) {
          qualitySourceIds[key] = field(quality['sourceId']);
        }
      }
      providers.add(
        PluginProvider(
          id: id(entry['id']),
          name: field(entry['name']),
          capabilities: actions,
          qualities: qualityNames.keys.toList(),
          qualityNames: qualityNames,
          qualitySourceIds: qualitySourceIds,
          searchTypes: SearchType.parse(entry['searchTypes']),
        ),
      );
    }
    return PluginManifest._(
      id(data['id']),
      field(data['name']),
      field(data['version']),
      data['author'] == null ? '' : field(data['author']),
      data['updateUrl'] == null ? null : pluginUrl(data['updateUrl']),
      providers,
      PluginProvider.parseAggregate(data['aggregate'], providers),
      adapter,
    );
  }
}

class PluginProvider {
  const PluginProvider({
    required this.id,
    required this.name,
    required this.capabilities,
    this.qualities = const [],
    this.qualityNames = const {},
    this.qualitySourceIds = const {},
    this.searchTypes = const [SearchType.song],
  });
  static const methods = {
    'search': 'search',
    'discover': 'discover',
    'playlist.detail': 'playlistDetail',
    'playlist.list': 'playlistList',
    'rank.detail': 'rankDetail',
    'music.resolve': 'resolve',
    'audio.transform': 'transformAudio',
    'lyrics.get': 'lyrics',
  };
  static const aggregateId = 'aggregate';

  static PluginProvider? parseAggregate(
    Object? data,
    List<PluginProvider> providers,
  ) {
    if (data == null) return null;
    if (data is! Map ||
        data['capabilities'] is! List ||
        providers.any((p) => p.id == aggregateId)) {
      throw const FormatException('聚合能力声明无效');
    }
    final capabilities = data['capabilities'] as List;
    if (capabilities.isEmpty ||
        !capabilities.every(
          (action) =>
              const ['search', 'discover', 'playlist.list'].contains(action) &&
              providers.any((p) => p.capabilities.contains(action)),
        )) {
      throw const FormatException('聚合能力声明无效');
    }
    final searchTypes = SearchType.parse(data['searchTypes']);
    if (capabilities.contains('search') &&
        !searchTypes.every(
          (type) => providers.any(
            (p) =>
                p.canSearch &&
                p.searchTypes.any(
                  (category) =>
                      category.type == type.type && category.kind == type.kind,
                ),
          ),
        )) {
      throw const FormatException('聚合搜索分类未声明在平台中');
    }
    return PluginProvider(
      id: aggregateId,
      name: '聚合',
      capabilities: capabilities.cast<String>().toSet().toList(),
      searchTypes: searchTypes,
    );
  }

  final String id, name;
  final List<String> capabilities, qualities;
  final Map<String, String> qualityNames, qualitySourceIds;
  final List<SearchType> searchTypes;
  bool get canSearch => capabilities.contains('search');
  bool get canResolve => capabilities.contains('music.resolve');
  bool get canGetLyrics => capabilities.contains('lyrics.get');
  bool get canDiscover => capabilities.contains('discover');
}

class SearchType {
  const SearchType(
    this.type,
    this.name,
    this.kind,
    this.paginated, {
    this.fromSongs = false,
  });
  static const song = SearchType('song', '单曲', 'song', true);
  static const _names = {
    'song': '单曲',
    'playlist': '歌单',
    'artist': '歌手',
    'album': '专辑',
  };
  final String type, name, kind;
  final bool paginated, fromSongs;

  static List<SearchType> parse(Object? entries) {
    if (entries == null) return const [song];
    if (entries is! List || entries.isEmpty) {
      throw const FormatException('搜索分类不能为空');
    }
    final types = <String>{};
    final result = entries.map((entry) {
      if (entry is! Map) throw const FormatException('搜索分类格式无效');
      final type = entry['type'];
      if (type is! String ||
          !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$').hasMatch(type) ||
          !types.add(type)) {
        throw const FormatException('搜索分类标识无效或重复');
      }
      final name = entry['name'] ?? _names[type];
      final kind = entry['kind'] ?? (_names.containsKey(type) ? type : 'item');
      final paginated = entry['paginated'] ?? true;
      final fromSongs = entry['fromSongs'] ?? false;
      if (fromSongs is! bool ||
          (fromSongs &&
              (paginated != false || !['artist', 'album'].contains(type))) ||
          name is! String ||
          name.trim().isEmpty ||
          paginated is! bool ||
          kind is! String ||
          !(kind == 'item' || _names.containsKey(kind)) ||
          (_names.containsKey(type) && kind != type)) {
        throw const FormatException('搜索分类名称、结果类型或分页设置无效');
      }
      return SearchType(
        type,
        name.trim(),
        kind,
        paginated,
        fromSongs: fromSongs,
      );
    }).toList();
    if (!types.contains('song') && result.any((t) => t.fromSongs)) {
      throw const FormatException('分组分类需要声明单曲搜索');
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    'name': name,
    'kind': kind,
    'paginated': paginated,
    if (fromSongs) 'fromSongs': true,
  };
}
