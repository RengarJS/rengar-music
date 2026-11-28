import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/ceru_runtime.dart';

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.source,
    this.album = '',
    this.cover,
    this.url,
    this.raw = const {},
  });
  final String id, title, artist, source, album;
  final String? cover, url;
  final Map<String, dynamic> raw;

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

  factory Song.fromCeru(Map<String, dynamic> json) {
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
      raw: json,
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

class MusicController extends ChangeNotifier {
  MusicController({AudioPlayer? player, CeruRuntime? runtime})
    : player = player ?? AudioPlayer(),
      runtime = runtime ?? CeruRuntime();
  final AudioPlayer player;
  final CeruRuntime runtime;
  SharedPreferences? _prefs;
  List<MusicSource> sources = [];
  List<Song> results = [];
  List<Song> queue = [];
  List<CeruProvider> searchProviders = [];
  String? selectedProvider;
  String? error;
  bool searching = false;
  bool hasSearched = false;
  bool _disposed = false;
  Song? current;
  int _searchGeneration = 0;

  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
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
    await _loadProviders();
    if (_disposed) return;
    player.currentIndexStream.listen((index) {
      if (index != null && index >= 0 && index < queue.length) {
        current = queue[index];
        notifyListeners();
      }
    });
    notifyListeners();
  }

  Future<void> _loadProviders() async {
    searchProviders = [];
    selectedProvider = null;
    final active = sources
        .where((source) => source.pluginId.isNotEmpty)
        .firstOrNull;
    if (active == null) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final script = await File('${dir.path}/sources/${active.id}.js')
          .readAsString();
      searchProviders = CeruManifest.parse(script).providers
          .where((provider) => provider.canSearch)
          .toList();
      selectedProvider =
          searchProviders
              .where((provider) => provider.id == 'kg')
              .firstOrNull
              ?.id ??
          searchProviders.firstOrNull?.id;
    } catch (_) {
      searchProviders = [];
    }
  }

  void selectProvider(String id) {
    if (!searchProviders.any((provider) => provider.id == id)) return;
    selectedProvider = id;
    _searchGeneration++;
    results = [];
    searching = false;
    error = null;
    hasSearched = false;
    notifyListeners();
  }

  Future<void> search(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) return;
    final generation = ++_searchGeneration;
    hasSearched = true;
    final available = sources
        .where((source) => source.pluginId.isNotEmpty)
        .toList();
    if (available.isEmpty) {
      error = '请先导入澜音插件';
      results = [];
      searching = false;
      notifyListeners();
      return;
    }
    searching = true;
    error = null;
    notifyListeners();
    try {
      final dir = await getApplicationSupportDirectory();
      final script = await File('${dir.path}/sources/${available.first.id}.js')
          .readAsString();
      final manifest = CeruManifest.parse(script);
      final searchable = manifest.providers.where((p) => p.canSearch).toList();
      if (searchable.isEmpty) throw const FormatException('插件未提供搜索能力');
      final provider =
          searchable.where((p) => p.id == selectedProvider).firstOrNull ??
          searchable.first;
      final data = await runtime.search(
        script: script,
        providerId: provider.id,
        query: query,
      );
      final found = data
          .map(Song.fromCeru)
          .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
          .toList();
      if (generation == _searchGeneration) results = found;
    } catch (_) {
      if (generation == _searchGeneration) {
        error = '插件搜索失败，请检查网络后重试';
        results = [];
      }
    } finally {
      if (generation == _searchGeneration && !_disposed) {
        searching = false;
        notifyListeners();
      }
    }
  }

  Future<void> importSource() async {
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
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/sources',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$id.js').writeAsBytes(bytes, flush: true);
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
    await _loadProviders();
    notifyListeners();
  }

  Future<void> removeSource(MusicSource source) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/sources/${source.id}.js');
    if (await file.exists()) await file.delete();
    sources = sources.where((item) => item.id != source.id).toList();
    await _saveSources();
    _searchGeneration++;
    results = [];
    searching = false;
    error = null;
    hasSearched = false;
    await _loadProviders();
    notifyListeners();
  }

  Future<void> _saveSources() async => _prefs?.setStringList(
    'sources',
    sources.map((s) => jsonEncode(s.toJson())).toList(),
  );

  Future<void> play(Song song) async {
    final url = Uri.tryParse(song.url ?? '');
    if (url == null || url.scheme != 'https' || url.host.isEmpty) {
      throw const FormatException('此歌曲没有可用的 HTTPS 播放地址');
    }
    await player.setAudioSource(
      AudioSource.uri(
        url,
        tag: MediaItem(
          id: song.id,
          title: song.title,
          artist: song.artist,
          album: song.album,
          artUri: song.cover == null ? null : Uri.tryParse(song.cover!),
        ),
      ),
    );
    queue = [song];
    current = song;
    notifyListeners();
    await player.play();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchGeneration++;
    player.dispose();
    super.dispose();
  }
}
