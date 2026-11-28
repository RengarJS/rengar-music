import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
}

class MusicSource {
  const MusicSource({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
  });
  final String id, name, version, author;
  Map<String, String> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'author': author,
  };
  factory MusicSource.fromJson(Map<String, dynamic> json) => MusicSource(
    id: json['id'] as String,
    name: json['name'] as String,
    version: json['version'] as String,
    author: json['author'] as String,
  );
}

class MusicController extends ChangeNotifier {
  MusicController({AudioPlayer? player, http.Client? client})
    : player = player ?? AudioPlayer(),
      _client = client ?? http.Client();
  final AudioPlayer player;
  final http.Client _client;
  SharedPreferences? _prefs;
  List<MusicSource> sources = [];
  List<Song> results = [];
  List<Song> queue = [];
  String endpoint = '';
  String? error;
  bool searching = false;
  bool hasSearched = false;
  bool _disposed = false;
  Song? current;
  int _searchGeneration = 0;

  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    endpoint = _prefs!.getString('search_endpoint') ?? '';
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
    player.currentIndexStream.listen((index) {
      if (index != null && index >= 0 && index < queue.length) {
        current = queue[index];
        notifyListeners();
      }
    });
    notifyListeners();
  }

  Future<void> setEndpoint(String value) async {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isNotEmpty &&
        (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty)) {
      throw const FormatException('请输入有效的 HTTPS 搜索服务地址');
    }
    endpoint = trimmed;
    _searchGeneration++;
    searching = false;
    results = [];
    error = null;
    hasSearched = false;
    await _prefs?.setString('search_endpoint', endpoint);
    notifyListeners();
  }

  Future<void> search(String keyword) async {
    final query = keyword.trim();
    if (query.isEmpty) return;
    final generation = ++_searchGeneration;
    hasSearched = true;
    if (endpoint.isEmpty) {
      error = '请先在设置中配置搜索服务';
      results = [];
      searching = false;
      notifyListeners();
      return;
    }
    searching = true;
    error = null;
    notifyListeners();
    try {
      final base = Uri.parse(endpoint);
      final uri = base.replace(
        queryParameters: {...base.queryParameters, 'q': query},
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw const FormatException('搜索服务返回错误，请稍后重试');
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map || data['songs'] is! List) {
        throw const FormatException('搜索结果格式不正确');
      }
      final found = (data['songs'] as List)
          .map((item) => Song.fromJson(Map<String, dynamic>.from(item as Map)))
          .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
          .toList();
      if (generation == _searchGeneration) results = found;
    } catch (_) {
      if (generation == _searchGeneration) {
        error = '搜索失败，请检查服务地址或网络后重试';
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
    if (size != null && size > 1024 * 1024) {
      throw const FormatException('请选择小于 1 MB 的音源文件');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > 1024 * 1024) {
      throw const FormatException('请选择小于 1 MB 的音源文件');
    }
    final script = utf8.decode(bytes);
    String metadata(String key) =>
        RegExp(
          '^\\s*\\*\\s*@$key\\s+(.+?)\\s*\$',
          multiLine: true,
        ).firstMatch(script)?.group(1)?.trim() ??
        '';
    final name = metadata('name');
    if (name.isEmpty || !script.contains('lx')) {
      throw const FormatException('无法识别音源信息，请检查文件');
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
        name: name,
        version: metadata('version'),
        author: metadata('author'),
      ),
    ];
    await _saveSources();
    notifyListeners();
  }

  Future<void> removeSource(MusicSource source) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/sources/${source.id}.js');
    if (await file.exists()) await file.delete();
    sources = sources.where((item) => item.id != source.id).toList();
    await _saveSources();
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
    _client.close();
    player.dispose();
    super.dispose();
  }
}
