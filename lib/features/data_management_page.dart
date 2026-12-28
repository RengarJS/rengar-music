import 'package:rengar_music/core/app_glass.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/global_notifications.dart';

class DataManagementPage extends StatefulWidget {
  const DataManagementPage({
    super.key,
    required this.music,
    required this.themeController,
  });
  final MusicController music;
  final AppThemeController themeController;

  @override
  State<DataManagementPage> createState() => _DataManagementPageState();
}

class _DataManagementPageState extends State<DataManagementPage> {
  bool busy = false;
  static const maxSize = 16 * 1024 * 1024;

  void message(String value) {
    if (mounted) GlobalNotifications.of(context).showMessage(value);
  }

  Future<void> exportData() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final backup = DataBackup(widget.music.storage);
      final contents = await backup.export();
      backup.parse(contents);
      final bytes = Uint8List.fromList(utf8.encode(contents));
      if (bytes.length > maxSize) {
        throw const FormatException('备份数据超过 16 MB，无法导出');
      }
      final timestamp = DateTime.now()
          .toIso8601String()
          .split('.')
          .first
          .replaceAll(':', '-');
      final uri = await FilePicker.saveFile(
        fileName: 'rengar-music-backup-$timestamp.json',
        mimeType: 'application/json',
        bytes: bytes,
      );
      if (uri != null) message('数据已导出');
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message('导出失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importData() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null) return;
      final size = await file.length();
      if (size != null && size > maxSize) {
        throw const FormatException('备份文件不能超过 16 MB');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > maxSize) throw const FormatException('备份文件不能超过 16 MB');
      final backup = DataBackup(widget.music.storage);
      final data = backup.parse(utf8.decode(bytes));
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => GlassAlertDialog(
          title: const Text('导入备份？'),
          content: const Text('导入会替换当前歌单、播放记录、搜索历史和应用设置，无法撤销。建议先导出当前数据。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('导入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final desktopLyrics = DesktopLyricsScope.maybeOf(context);
      if (widget.music.player.playing) await widget.music.player.pause();
      await backup.restore(data);
      if (data.containsKey(DesktopLyrics.preferenceKey)) {
        await desktopLyrics?.reloadStyle();
      }
      if (data.containsKey(AudioMixingController.preferenceKey)) {
        await audioMixing.load(playing: widget.music.player.playing);
      }
      if (data.containsKey(AudioCache.preferenceKey)) {
        await widget.music.audioCache.reloadLimit();
      }
      await widget.music.reloadBackupData();
      final color =
          AppThemeColor.values
              .where((value) => value.name == data['theme_color'])
              .firstOrNull ??
          AppThemeColor.lavender;
      final mode =
          ThemeMode.values
              .where((value) => value.name == data['theme_mode'])
              .firstOrNull ??
          ThemeMode.system;
      widget.themeController.applyRestored(color, mode);
      message('数据已导入');
    } on FormatException catch (error) {
      message(error.message.isEmpty ? '备份文件无效' : error.message);
    } catch (_) {
      message('导入失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
    children: [
      const GlassCard(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            '备份包含本地歌单、最近播放、播放排行、搜索历史和应用设置。不包含插件文件、播放队列、下载的歌曲或音乐缓存。更换设备后请重新导入音源。',
          ),
        ),
      ),
      const SizedBox(height: 8),
      GlassCard(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            ListTile(
              leading: const SettingsIconBadge(
                icon: SolarIconsBold.export,
                color: Color(0xff1683e8),
              ),
              title: const Text('导出数据'),
              subtitle: const Text('将备份保存为 JSON 文件'),
              trailing: const Icon(SolarIconsOutline.altArrowRight, size: 20),
              onTap: busy ? null : exportData,
            ),
            const Divider(height: 1, indent: 72, endIndent: 16),
            ListTile(
              leading: const SettingsIconBadge(
                icon: SolarIconsBold.import,
                color: Color(0xff35a072),
              ),
              title: const Text('导入数据'),
              subtitle: const Text('从备份文件恢复'),
              trailing: const Icon(SolarIconsOutline.altArrowRight, size: 20),
              onTap: busy ? null : importData,
            ),
          ],
        ),
      ),
      if (busy)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
    ],
  );
}
