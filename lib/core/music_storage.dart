import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Stores device-local music data (imported local audio index, plugins,
/// playback queue, downloads, and local settings backup helpers).
class MusicStorage {
  Future<SharedPreferences>? _preferences;
  final Map<String, Future<void>> _writes = {};

  Future<SharedPreferences> get _prefs =>
      _preferences ??= SharedPreferences.getInstance();

  Future<void> initialize() async {
    await _prefs;
  }

  Future<String?> readLocalAudio() async =>
      (await _prefs).getString('music.local_audio');

  Future<void> saveLocalAudio(String value) =>
      _write('music.local_audio', (prefs) async {
        if (!await prefs.setString('music.local_audio', value)) {
          throw StateError('保存本地歌曲失败');
        }
      });

  Future<List<String>> readSearchHistory() async =>
      (await _prefs).getStringList('music.search_history') ?? [];

  Future<void> saveSearchHistory(List<String> value) {
    final snapshot = List<String>.of(value);
    return _write('music.search_history', (prefs) async {
      await prefs.setStringList('music.search_history', snapshot);
    });
  }

  Future<List<String>> readSources() async =>
      (await _prefs).getStringList('js_plugins_v1') ?? [];

  Future<Map<String, dynamic>?> readPlatformQualities() =>
      _readJson('music.platform_qualities');

  Future<void> savePlatformQualities(Map<String, dynamic> value) =>
      _saveJson('music.platform_qualities', value);

  Future<String?> readSelectedSource() async =>
      (await _prefs).getString('selected_js_plugin_v1');

  Future<Map<String, dynamic>?> readSelectedProviders() =>
      _readJson('music.selected_providers');

  Future<void> saveSelectedProviders(Map<String, String> value) =>
      _saveJson('music.selected_providers', value);

  static const _queueKey = 'music.playback_queue';
  static const _positionKey = 'music.playback_position';
  int? _queueRevision;

  Future<Map<String, dynamic>?> readPlaybackQueue() async {
    final queue = await _readJson(_queueKey);
    if (queue == null) return null;
    final revision = queue['revision'];
    if (revision is int) {
      _queueRevision = revision;
      final progress = await _readJson(_positionKey);
      if (progress?['revision'] == revision && progress?['positionMs'] is int) {
        queue['positionMs'] = progress!['positionMs'];
      }
    }
    return queue;
  }

  Future<Map<String, dynamic>?> readDownloads() => _readJson('music.downloads');

  Future<void> saveDownloads(Map<String, dynamic> value) =>
      _saveJson('music.downloads', value, checkResult: true);

  Future<Map<String, dynamic>?> _readJson(String key) async {
    final value = (await _prefs).getString(key);
    return value == null ? null : jsonDecode(value) as Map<String, dynamic>;
  }

  Future<void> saveSources(List<String> value) {
    final snapshot = List<String>.of(value);
    return _write('js_plugins_v1', (prefs) async {
      await prefs.setStringList('js_plugins_v1', snapshot);
    });
  }

  Future<void> saveSelectedSource(String? value) =>
      _write('selected_js_plugin_v1', (prefs) async {
        if (value == null) {
          await prefs.remove('selected_js_plugin_v1');
        } else {
          await prefs.setString('selected_js_plugin_v1', value);
        }
      });

  Future<void> savePlaybackQueue(Map<String, dynamic> value) {
    final now = DateTime.now().microsecondsSinceEpoch;
    final revision = now > (_queueRevision ?? 0) ? now : _queueRevision! + 1;
    _queueRevision = revision;
    return _saveJson(_queueKey, {
      ...value,
      'revision': revision,
    }, checkResult: true);
  }

  // A delayed write from the previous track must never seek the next one.
  Future<void> savePlaybackPosition(int milliseconds) {
    final revision = _queueRevision;
    if (revision == null) return Future.value();
    return _saveJson(_positionKey, {
      'revision': revision,
      'positionMs': milliseconds,
    }, checkResult: true);
  }

  Future<void> _saveJson(
    String key,
    Map<String, dynamic> value, {
    bool checkResult = false,
  }) {
    final snapshot = jsonEncode(value);
    return _write(key, (prefs) async {
      final saved = await prefs.setString(key, snapshot);
      if (checkResult && !saved) throw StateError('保存播放列表失败');
    });
  }

  Future<void> _write(
    String key,
    Future<void> Function(SharedPreferences) write,
  ) {
    final previous = _writes[key] ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) async {
      await write(await _prefs);
    });
    _writes[key] = next;
    return next;
  }
}
