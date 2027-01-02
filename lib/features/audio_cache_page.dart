import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/settings_action.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

class AudioCachePage extends StatefulWidget {
  const AudioCachePage({super.key, required this.cache});

  final AudioCache cache;

  @override
  State<AudioCachePage> createState() => _AudioCachePageState();
}

class _AudioCachePageState extends State<AudioCachePage> {
  final limit = TextEditingController();
  bool loading = true;
  bool busy = false;
  bool loadFailed = false;
  String? error;
  int? used;

  Future<void> refreshUsage() async {
    try {
      used = await widget.cache.usedBytes();
    } catch (_) {
      used = null;
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loadFailed && mounted) {
      setState(() {
        loading = true;
        loadFailed = false;
        error = null;
      });
    }
    try {
      await widget.cache.loadLimit();
      await refreshUsage();
      if (!mounted) return;
      limit.text = '${widget.cache.maxBytes ~/ AudioCache.bytesPerMegabyte}';
    } catch (_) {
      if (!mounted) return;
      loadFailed = true;
      error = '读取缓存设置失败';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    limit.dispose();
    super.dispose();
  }

  void message(String value) {
    if (mounted) GlobalNotifications.of(context).showMessage(value);
  }

  Future<void> saveLimit() async {
    if (busy) return;
    final value = limit.text.trim();
    if (!AudioCache.validLimit(value)) {
      setState(() => error = '请输入至少 500 MB 的有效整数');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.cache.setLimitMegabytes(int.parse(value));
      await refreshUsage();
      message('缓存上限已保存');
    } catch (_) {
      message('保存缓存上限失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => GlassAlertDialog(
        title: const Text('清空音乐缓存？'),
        content: const Text('清空后，播放过的音乐需要重新加载。已下载的歌曲不受影响。'),
        actions: [
          GlassButton.ghost(
            onPressed: () => Navigator.pop(context, false),
            label: const Text('取消'),
          ),
          GlassButton.destructive(
            onPressed: () => Navigator.pop(context, true),
            label: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || busy) return;
    setState(() => busy = true);
    try {
      await widget.cache.clear();
      await refreshUsage();
      message('音乐缓存已清空');
    } catch (_) {
      message('清空音乐缓存失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    return ListView(
      padding: settingsPagePadding(context),
      children: [
        AppSection(
          title: '缓存上限',
          footer: '超过上限时，较久未使用的音乐缓存会被自动清理。',
          trailing: loadFailed
              ? RetryRefreshButton.compact(
                  tooltip: '重新读取',
                  onPressed: loading ? null : load,
                )
              : null,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '容量上限（MB）',
                    style: TextStyle(
                      fontSize: 12.8,
                      fontWeight: FontWeight.w600,
                      color: silk.label2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: limit,
                          enabled: !loading && !busy && !loadFailed,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            suffixText: 'MB',
                            helperText: '最低 500 MB',
                            errorText: error,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GlassButton.primary(
                        compact: true,
                        onPressed: loading || busy || loadFailed
                            ? null
                            : saveLimit,
                        label: const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        AppSection(
          children: [
            AppListRow(
              leading: const SettingsIconBadge(
                icon: SolarIconsBold.broom,
                color: Color(0xffd06a64),
              ),
              title: const Text('清空音乐缓存'),
              subtitle: loading
                  ? null
                  : Text(
                      used == null
                          ? '无法读取缓存大小'
                          : '已占用 ${(used! / AudioCache.bytesPerMegabyte).toStringAsFixed(1)} MB',
                    ),
              trailing: Icon(
                SolarIconsOutline.trashBinMinimalistic,
                size: 19,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onTap: busy ? null : clear,
            ),
          ],
        ),
      ],
    );
  }
}
