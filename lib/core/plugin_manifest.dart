import 'dart:convert';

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
    this.endpoint,
    this.updateUrl,
    this.providers,
  );
  final String id, name, version, author;
  final Uri endpoint;
  final Uri? updateUrl;
  final List<PluginProvider> providers;

  factory PluginManifest.parse(String text) {
    if (!text.trimLeft().startsWith('{')) {
      throw const FormatException('请导入 Rengar Music v1 JSON 插件');
    }
    final data = jsonDecode(text);
    if (data is! Map ||
        data['apiVersion'] is! int ||
        data['apiVersion'] != 1 ||
        data['type'] != 'http') {
      throw const FormatException('不支持的插件协议或类型');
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

    final entries = data['providers'];
    if (entries is! List || entries.isEmpty) {
      throw const FormatException('插件未声明平台');
    }
    final providers = <PluginProvider>[];
    final ids = <String>{};
    for (final entry in entries) {
      if (entry is! Map || !ids.add(id(entry['id']))) {
        throw const FormatException('平台无效或标识重复');
      }
      final actions = strings(entry['capabilities']);
      if (actions.isEmpty || !PluginProvider.actions.containsAll(actions)) {
        throw const FormatException('未声明有效的平台能力');
      }
      providers.add(
        PluginProvider(
          id: id(entry['id']),
          name: field(entry['name']),
          capabilities: actions,
          qualities: strings(entry['qualities'] ?? []),
          icon: entry['icon'] == null
              ? null
              : pluginUrl(entry['icon']).toString(),
        ),
      );
    }
    return PluginManifest._(
      id(data['id']),
      field(data['name']),
      field(data['version']),
      data['author'] == null ? '' : field(data['author']),
      pluginUrl(data['endpoint']),
      data['updateUrl'] == null ? null : pluginUrl(data['updateUrl']),
      providers,
    );
  }
}

class PluginProvider {
  const PluginProvider({
    required this.id,
    required this.name,
    required this.capabilities,
    this.qualities = const [],
    this.icon,
  });
  static const actions = {
    'search',
    'playlist.search',
    'playlist.categories',
    'playlist.list',
    'playlist.detail',
    'rank.list',
    'rank.detail',
    'music.resolve',
    'lyrics.get',
  };
  final String id, name;
  final String? icon;
  final List<String> capabilities, qualities;
  bool get canSearch => capabilities.contains('search');
  bool get canResolve => capabilities.contains('music.resolve');
  bool get canGetLyrics => capabilities.contains('lyrics.get');
  bool get canListCharts =>
      capabilities.contains('rank.list') &&
      capabilities.contains('rank.detail');
  bool get canListPlaylists =>
      capabilities.contains('playlist.list') &&
      capabilities.contains('playlist.detail');
}
