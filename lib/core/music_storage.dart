import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Stores music data for the JavaScript plugin model.
class MusicStorage {
  Future<SharedPreferences>? _preferences;
  final Map<String, Future<void>> _writes = {};

  Future<SharedPreferences> get _prefs =>
      _preferences ??= SharedPreferences.getInstance();

  Future<void> initialize() async {
    await _prefs;
  }

  Future<String?> readLibrary() async =>
      (await _prefs).getString('music.local_library');

  Future<Map<String, dynamic>?> readRecentPlays() =>
      _readJson('music.recent_plays');

  Future<Map<String, dynamic>?> readPlayCounts() =>
      _readJson('music.play_counts');

  Future<List<String>> readSearchHistory() async =>
      (await _prefs).getStringList('music.search_history') ?? [];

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

  Future<Map<String, dynamic>?> readPlaybackQueue() =>
      _readJson('music.playback_queue');

  Future<Map<String, dynamic>?> readDownloads() => _readJson('music.downloads');

  Future<void> saveDownloads(Map<String, dynamic> value) =>
      _saveJson('music.downloads', value, checkResult: true);

  Future<Map<String, dynamic>?> _readJson(String key) async {
    final value = (await _prefs).getString(key);
    return value == null ? null : jsonDecode(value) as Map<String, dynamic>;
  }

  Future<void> saveLibrary(String value) =>
      _write('music.local_library', (prefs) async {
        if (!await prefs.setString('music.local_library', value)) {
          throw StateError('保存歌单失败');
        }
      });

  Future<void> saveRecentPlays(Map<String, dynamic> value) =>
      _saveJson('music.recent_plays', value);

  Future<void> savePlayCounts(Map<String, dynamic> value) =>
      _saveJson('music.play_counts', value, checkResult: true);

  Future<void> saveSearchHistory(List<String> value) {
    final snapshot = List<String>.of(value);
    return _write('music.search_history', (prefs) async {
      await prefs.setStringList('music.search_history', snapshot);
    });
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

  Future<void> savePlaybackQueue(Map<String, dynamic> value) =>
      _saveJson('music.playback_queue', value, checkResult: true);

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

  Future<Map<String, Object?>> readBackupValues(List<String> keys) async {
    await Future.wait(
      _writes.values.map((write) => write.catchError((Object _) {})),
    );
    final prefs = await _prefs;
    return {for (final key in keys) key: prefs.get(key)};
  }

  Future<void> restoreBackupValues(Map<String, Object?> values) async {
    final previous = await readBackupValues(values.keys.toList());
    Future<void> apply(Map<String, Object?> snapshot) async {
      for (final entry in snapshot.entries) {
        await _write(entry.key, (prefs) async {
          final value = entry.value;
          final bool saved;
          if (value == null) {
            saved = await prefs.remove(entry.key);
          } else if (value is String) {
            saved = await prefs.setString(entry.key, value);
          } else if (value is List<String>) {
            saved = await prefs.setStringList(entry.key, value);
          } else {
            throw StateError('不支持的数据类型');
          }
          if (!saved) throw StateError('保存备份数据失败');
        });
      }
    }

    try {
      await apply(values);
    } catch (_) {
      await apply(previous);
      rethrow;
    }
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
