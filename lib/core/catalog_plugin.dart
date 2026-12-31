part of 'music.dart';

/// The catalog lives outside the user-managed plugin list. Its stable ID is
/// also used for saved playlist references and source-specific preferences.
class CatalogPlugin {
  const CatalogPlugin(this.source, this.script);
  static const id = 'rengar.official.data';
  static const platforms = {'tx', 'wy', 'kg', 'kw', 'mg', 'qs', 'am'};
  final MusicSource source;
  final String script;
}

class CatalogStore {
  const CatalogStore({
    this.api = const ApiClient(),
    this.directory = getApplicationSupportDirectory,
  });

  final ApiClient api;
  final Future<Directory> Function() directory;
  static const _downloadPath = '/plugin/data.js';

  Future<File> _file() async =>
      File('${(await directory()).path}/catalog/data.js');

  static void _validate(MusicSource source) {
    final ids = source.platforms.map((p) => p.id).toSet();
    if (source.id != CatalogPlugin.id ||
        source.pluginId != CatalogPlugin.id ||
        source.isAdapter ||
        source.adapterId != null ||
        compareSourceVersions(source.version, '0') == null ||
        !ids.containsAll(CatalogPlugin.platforms) ||
        source.platforms.any(
          (p) =>
              p.canResolve ||
              p.capabilities.contains('audio.transform') ||
              !_hasCatalogFeatures(p),
        )) {
      throw const FormatException('平台数据插件声明无效');
    }
  }

  // A single atomic file keeps inspected metadata and script together, even
  // when the app is terminated during installation. No Worker on cache hits.
  Future<CatalogPlugin?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final end = bytes.indexOf(10);
    if (end < 3 || bytes[0] != 47 || bytes[1] != 47) return null;
    final header =
        jsonDecode(utf8.decode(bytes.sublist(2, end))) as Map<String, dynamic>;
    final body = bytes.sublist(end + 1);
    if (body.isEmpty ||
        body.length > maxSourceBytes ||
        sha256.convert(body).toString() != header['sha256']) {
      return null;
    }
    final source = MusicSource.fromJson(header);
    _validate(source);
    return CatalogPlugin(source, utf8.decode(body));
  }

  Future<CatalogPlugin?> update(CatalogPlugin? current) async {
    // Only the configured backend can distribute executable code, even when
    // a version response supplies an absolute URL or the server redirects.
    final url = pluginUrl('${api.baseUrl}$_downloadPath');
    final meta = await api.post('plugin/version', const {}, false);
    final version = meta['version'];
    final size = meta['size'];
    final hash = meta['sha256'];
    if (meta['id'] != CatalogPlugin.id ||
        meta['downloadUrl'] != _downloadPath ||
        version is! String ||
        compareSourceVersions(version, '0') == null ||
        size is! int ||
        size <= 0 ||
        size > maxSourceBytes ||
        hash is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('平台数据插件版本信息无效');
    }
    if (current != null &&
        compareSourceVersions(version, current.source.version)! <= 0) {
      return null;
    }
    final bytes = await downloadSource(url.toString(), allowRedirects: false);
    if (bytes.length != size || sha256.convert(bytes).toString() != hash) {
      throw const FormatException('平台数据插件下载校验失败');
    }
    final script = utf8.decode(bytes);
    final manifest = await PluginEngine.inspect(script);
    final source = MusicController._sourceFromManifest(
      CatalogPlugin.id,
      manifest,
    );
    _validate(source);
    if (source.version != version) {
      throw const FormatException('平台数据插件版本不一致');
    }
    final file = await _file();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    try {
      final header = jsonEncode({...source.toJson(), 'sha256': hash});
      await temporary.writeAsBytes([
        ...utf8.encode('//$header\n'),
        ...bytes,
      ], flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    return CatalogPlugin(source, script);
  }
}
