import 'package:rengar_music/core/glass_settings.dart';

import 'dart:convert';

import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/lyrics_size_preference.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/record_icon_preference.dart';

/// A portable backup of user-managed data, excluding device-local files.
class DataBackup {
  DataBackup(this.storage);
  final MusicStorage storage;

  static const keys = <String>[
    'music.local_library',
    'music.recent_plays',
    'music.play_counts',
    'music.search_history',
    'theme_color',
    'theme_mode',
    DesktopCloseController.preferenceKey,
    DesktopLyrics.preferenceKey,
    RecordIconPreference.key,
    GlassSettings.key,
    DuoMode.key,
    DuoMode.buttonsKey,
    LyricsSizePreference.key,
    AudioMixingController.preferenceKey,
    AudioCache.preferenceKey,
  ];

  Future<String> export() async {
    await LyricsSizePreference.waitForPendingWrites();
    await GlassSettings.wait();
    final data = await storage.readBackupValues(keys);
    data[GlassSettings.key] ??= GlassSettings.current.value.encode();
    return jsonEncode({
      'format': 'rengar-music-backup',
      'version': 2,
      'data': data,
    });
  }

  Map<String, Object?> parse(String contents) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map ||
          decoded['format'] != 'rengar-music-backup' ||
          decoded['version'] != 2 ||
          decoded['data'] is! Map) {
        throw const FormatException();
      }
      final raw = decoded['data'] as Map;
      // Earlier v2 backups predate the Duo player.
      raw.putIfAbsent(DuoMode.key, () => null);
      raw.putIfAbsent(DuoMode.buttonsKey, () => null);
      if (!raw.containsKey(GlassSettings.key)) {
        final legacy = raw.remove(GlassSettings.legacyKey) as String?;
        raw[GlassSettings.key] = GlassSettings.decode(
          null,
          legacy: legacy,
        ).encode();
      }
      if (raw.length != keys.length || !keys.every(raw.containsKey)) {
        throw const FormatException();
      }
      final data = Map<String, Object?>.from(raw);
      for (final key in data.keys.where(
        (key) => key != 'music.search_history',
      )) {
        if (data[key] != null && data[key] is! String) {
          throw const FormatException();
        }
      }
      final history = data['music.search_history'];
      if (history != null &&
          (history is! List || history.any((v) => v is! String))) {
        throw const FormatException();
      }
      if (history is List) {
        data['music.search_history'] = history.cast<String>().toList();
      }
      final library = data['music.local_library'] as String?;
      if (library != null) decodeLocalLibrary(library);
      final recent = data['music.recent_plays'] as String?;
      if (recent != null) {
        final value = jsonDecode(recent) as Map<String, dynamic>;
        if (value['version'] != 1) throw const FormatException();
        LocalPlaylist.fromJson({
          'id': 'recent',
          'name': '',
          'songs': value['songs'],
        });
      }
      final counts = data['music.play_counts'] as String?;
      if (counts != null) {
        final value = jsonDecode(counts) as Map<String, dynamic>;
        if (value['version'] != 1 || value['entries'] is! List) {
          throw const FormatException();
        }
        final songs = <Song>[];
        for (final item in value['entries'] as List) {
          final entry = Map<String, dynamic>.from(item as Map);
          if (entry['count'] is! int || (entry['count'] as int) < 1) {
            throw const FormatException();
          }
          final song = LocalPlaylist.fromJson({
            'id': 'ranking',
            'name': '',
            'songs': [entry['song']],
          }).songs.single;
          if (songs.any((existing) => sameSong(existing, song))) {
            throw const FormatException();
          }
          songs.add(song);
        }
      }
      final color = data['theme_color'];
      if (color != null &&
          !AppThemeColor.values.any((value) => value.name == color)) {
        throw const FormatException();
      }
      if (data['theme_mode'] != null &&
          !['system', 'light', 'dark'].contains(data['theme_mode'])) {
        throw const FormatException();
      }
      final closeAction = data[DesktopCloseController.preferenceKey];
      if (closeAction != null && !['minimize', 'quit'].contains(closeAction)) {
        throw const FormatException();
      }
      final recordIcon = data[RecordIconPreference.key];
      if (recordIcon != null && !['visible', 'hidden'].contains(recordIcon)) {
        throw const FormatException();
      }
      data[GlassSettings.key] = GlassSettings.decode(
        data[GlassSettings.key] as String?,
      ).encode();
      final lyricsSize = data[LyricsSizePreference.key];
      if (lyricsSize != null &&
          !LyricsSizePreference.valid(lyricsSize as String)) {
        throw const FormatException();
      }
      final mixing = data[AudioMixingController.preferenceKey];
      DuoMode.decodeButtons(data[DuoMode.buttonsKey] as String?);
      final style = data[DuoMode.key];
      if ((mixing != null && !['enabled', 'disabled'].contains(mixing)) ||
          (style != null &&
              !PlayerStyle.values.any((item) => item.code == style))) {
        throw const FormatException();
      }
      final cacheLimit = data[AudioCache.preferenceKey];
      if (cacheLimit != null && !AudioCache.validLimit(cacheLimit as String)) {
        throw const FormatException();
      }
      final desktopLyrics = data[DesktopLyrics.preferenceKey];
      if (desktopLyrics != null) {
        final style = jsonDecode(desktopLyrics as String);
        if (style is! Map<String, dynamic>) throw const FormatException();
        DesktopLyricsStyle.fromJson(style);
      }
      return data;
    } catch (_) {
      throw const FormatException('备份文件无效或版本不受支持');
    }
  }

  Future<void> restore(Map<String, Object?> data) async {
    await LyricsSizePreference.waitForPendingWrites();
    await GlassSettings.wait();
    await storage.restoreBackupValues(data);
    if (data.containsKey(GlassSettings.key)) {
      GlassSettings.current.value = GlassSettings.decode(
        data[GlassSettings.key] as String?,
      );
    }
    if (data.containsKey(DuoMode.buttonsKey)) {
      DuoMode.buttons.value = DuoMode.decodeButtons(
        data[DuoMode.buttonsKey] as String?,
      );
    }
    if (data.containsKey(DuoMode.key)) {
      DuoMode.style.value = PlayerStyle.decode(data[DuoMode.key] as String?);
    }
    if (data.containsKey(DesktopCloseController.preferenceKey)) {
      DesktopCloseController.preferenceChanges.value++;
    }
    if (data.containsKey(RecordIconPreference.key)) {
      RecordIconPreference.changes.value++;
    }
    if (data.containsKey(LyricsSizePreference.key)) {
      LyricsSizePreference.changes.value++;
    }
  }
}
