import 'dart:convert';

/// Reads an issued plugin's JSON manifest without executing its code.
class CeruManifest {
  const CeruManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.providers,
    required this.actions,
  });

  final String id, name, version, author;
  final List<CeruProvider> providers;
  final List<String> actions;

  factory CeruManifest.parse(String script) {
    final match = RegExp(r'exports\.manifest\s*=\s*\{').firstMatch(script);
    if (match == null) throw const FormatException('不是受支持的澜音插件');
    final start = match.end - 1;
    var depth = 0;
    var quoted = false;
    var escaped = false;
    var end = -1;
    for (var i = start; i < script.length; i++) {
      final char = script[i];
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          quoted = false;
        }
      } else if (char == '"') {
        quoted = true;
      } else if (char == '{') {
        depth++;
      } else if (char == '}' && --depth == 0) {
        end = i + 1;
        break;
      }
    }
    if (end < 0) throw const FormatException('插件清单不完整');
    final decoded = jsonDecode(script.substring(start, end));
    if (decoded is! Map<String, dynamic>) throw const FormatException('插件清单无效');
    final engines = decoded['engines'];
    if (decoded['manifestVersion'] != 3 ||
        engines is! Map ||
        engines['logicRuntime'] != 'ceru-js@1') {
      throw const FormatException('不支持的澜音插件协议版本');
    }
    final id = decoded['id'];
    final name = decoded['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) {
      throw const FormatException('插件缺少名称或标识');
    }
    final provides = decoded['provides'];
    if (provides is! Map || provides['providers'] is! List) {
      throw const FormatException('插件未声明音乐平台');
    }
    final providers = <CeruProvider>[];
    for (final item in provides['providers'] as List) {
      if (item is Map &&
          item['id'] is String &&
          item['name'] is String &&
          item['protocols'] is List) {
        providers.add(
          CeruProvider(
            id: item['id'] as String,
            name: item['name'] as String,
            protocols: (item['protocols'] as List).whereType<String>().toList(),
            qualities:
                (item['qualities'] is List
                        ? item['qualities'] as List
                        : const [])
                    .whereType<String>()
                    .where((quality) => quality.isNotEmpty)
                    .toSet()
                    .toList(),
          ),
        );
      }
    }
    final actions =
        (provides['actions'] is List ? provides['actions'] as List : const [])
            .whereType<Map>()
            .map((item) => item['id'])
            .whereType<String>()
            .toList();
    if (providers.isEmpty || !script.contains('exports.activate')) {
      throw const FormatException('插件缺少平台或运行入口');
    }
    return CeruManifest(
      id: id,
      name: name,
      version: decoded['version'] is String ? decoded['version'] as String : '',
      author: decoded['author'] is String ? decoded['author'] as String : '',
      providers: providers,
      actions: actions,
    );
  }
}

class CeruProvider {
  const CeruProvider({
    required this.id,
    required this.name,
    required this.protocols,
    this.qualities = const [],
  });
  final String id, name;
  final List<String> protocols;
  final List<String> qualities;
  bool get canSearch => protocols.contains('music.search@1');
  bool get canResolve => protocols.contains('music.resolve@1');
  bool get canGetLyrics => protocols.contains('music.lyrics@1');
  bool get canListPlaylists =>
      protocols.contains('music.list@1') &&
      protocols.contains('music.playlist@1');
}
