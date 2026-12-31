import 'dart:convert';

import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/core/lyrics_size_preference.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/record_icon_preference.dart';

/// A portable backup of local application settings (excluding cloud account data and local files).
class DataBackup {
  DataBackup(this.storage);
  final MusicStorage storage;

  static const keys = <String>[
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
      'version': 3,
      'data': data,
    });
  }

  Map<String, Object?> parse(String contents) {
    try {
      final decoded = jsonDecode(contents);
      if (decoded is! Map ||
          decoded['format'] != 'rengar-music-backup' ||
          decoded['version'] != 3 ||
          decoded['data'] is! Map) {
        throw const FormatException();
      }
      final raw = decoded['data'] as Map;
      if (raw.length != keys.length || !keys.every(raw.containsKey)) {
        throw const FormatException();
      }
      final data = Map<String, Object?>.from(raw);
      for (final value in data.values) {
        if (value != null && value is! String) {
          throw const FormatException();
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
