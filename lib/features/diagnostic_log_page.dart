import 'package:rengar_music/core/app_glass.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/features/global_notifications.dart';

class DiagnosticLogPage extends StatefulWidget {
  const DiagnosticLogPage({super.key, this.log});

  final DiagnosticLog? log;

  @override
  State<DiagnosticLogPage> createState() => _DiagnosticLogPageState();
}

class _DiagnosticLogPageState extends State<DiagnosticLogPage> {
  DiagnosticLog get logStore => widget.log ?? DiagnosticLog.instance;
  late Future<String> contents = logStore.read();
  bool clearing = false;

  void refresh() {
    setState(() {
      contents = logStore.read();
    });
  }

  Future<void> clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => GlassAlertDialog(
        title: const Text('清空日志？'),
        content: const Text('清空后将无法恢复已记录的错误信息。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => clearing = true);
    try {
      await logStore.clear();
      if (mounted) refresh();
    } catch (_) {
      if (mounted) GlobalNotifications.of(context).showMessage('清空日志失败，请重试');
    } finally {
      if (mounted) setState(() => clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FutureBuilder<String>(
      future: contents,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final log = snapshot.hasError ? '' : snapshot.data ?? '';
        final hasLog = !loading && log.isNotEmpty;
        return LayoutBuilder(
          builder: (context, constraints) => ListView(
            padding: EdgeInsets.fromLTRB(
              constraints.maxWidth < 500 ? 16 : 24,
              16,
              constraints.maxWidth < 500 ? 16 : 24,
              32,
            ),
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GlassCard(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const SettingsIconBadge(
                                    icon: SolarIconsBold.dangerCircle,
                                    color: Color(0xffe58530),
                                    size: 42,
                                    iconSize: 22,
                                    radius: 12,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '应用诊断',
                                          style: theme.textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '记录应用和播放错误',
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Text(
                                '日志保存在本机。复制前请检查内容，其中可能包含歌曲、音源和设备信息。',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: loading || clearing
                                        ? null
                                        : refresh,
                                    icon: const Icon(
                                      SolarIconsOutline.refresh,
                                      size: 19,
                                    ),
                                    label: const Text('刷新'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: hasLog && !clearing
                                        ? clear
                                        : null,
                                    icon: const Icon(
                                      SolarIconsOutline.trashBinMinimalistic,
                                      size: 19,
                                    ),
                                    label: const Text('清空日志'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('日志内容', style: theme.textTheme.titleMedium),
                              const SizedBox(height: 16),
                              if (loading)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 36),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                )
                              else if (snapshot.hasError)
                                _LogStatus(
                                  icon: SolarIconsOutline.dangerCircle,
                                  title: '读取日志失败',
                                  detail: '请点击刷新重试',
                                )
                              else if (log.isEmpty)
                                _LogStatus(
                                  icon: SolarIconsOutline.checkCircle,
                                  title: '暂无日志',
                                  detail: '应用或播放出现错误时会记录在这里',
                                )
                              else
                                _LogEntries(contents: log),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LogStatus extends StatelessWidget {
  const _LogStatus({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Icon(icon, size: 38, color: theme.colorScheme.primary),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogEntry {
  const _LogEntry(this.title, this.time, this.details, this.raw);
  final String title;
  final String? time;
  final String details;
  final String raw;
}

List<_LogEntry> _parseEntries(String contents) {
  final header = RegExp(
    r'^\[(\d{4}-\d{2}-\d{2}T[^\]\r\n]+)\] ([^\r\n]+)\r?$',
    multiLine: true,
  );
  final matches = header.allMatches(contents).toList();
  final entries = <_LogEntry>[];
  if (matches.isEmpty) return [_LogEntry('日志内容', null, contents, contents)];
  if (matches.first.start > 0) {
    final prefix = contents.substring(0, matches.first.start).trim();
    if (prefix.isNotEmpty) entries.add(_LogEntry('日志内容', null, prefix, prefix));
  }
  for (var i = 0; i < matches.length; i++) {
    final match = matches[i];
    final end = i + 1 < matches.length ? matches[i + 1].start : contents.length;
    final date = DateTime.tryParse(match[1]!);
    entries.add(
      _LogEntry(
        match[2]!,
        date == null ? match[1] : _formatLogTime(date),
        contents.substring(match.end, end).trim(),
        contents.substring(match.start, end).trimRight(),
      ),
    );
  }
  return entries;
}

String _formatLogTime(DateTime date) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}:${two(date.second)}';
}

class _LogEntries extends StatelessWidget {
  const _LogEntries({required this.contents});
  final String contents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = _parseEntries(contents);
    return Column(
      children: [
        for (var i = entries.length - 1; i >= 0; i--) ...[
          if (i < entries.length - 1) const Divider(height: 1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ExpansionTile(
                  key: ValueKey('$i:${entries[i].title}:${entries[i].time}'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 16),
                  title: Text(
                    entries[i].title,
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: entries[i].time == null
                      ? null
                      : Text(entries[i].time!),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(
                        entries[i].details,
                        style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: IconButton(
                  tooltip: '复制此条日志',
                  icon: const Icon(
                    SolarIconsOutline.documentsMinimalistic,
                    size: 20,
                  ),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: entries[i].raw),
                    );
                    if (context.mounted) {
                      GlobalNotifications.of(context).showMessage('日志已复制');
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
