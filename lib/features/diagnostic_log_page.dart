import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/settings_action.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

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
        return ListView(
          padding: settingsPagePadding(context),
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSection(
                      title: '日志内容',
                      footer: '日志保存在本机。复制前请检查内容，其中可能包含歌曲、音源和设备信息。',
                      trailing: Wrap(
                        spacing: 8,
                        children: [
                          GlassButton.secondary(
                            compact: true,
                            onPressed: loading || clearing ? null : refresh,
                            icon: const Icon(
                              SolarIconsOutline.refresh,
                              size: 16,
                            ),
                            label: const Text('刷新'),
                          ),
                          GlassButton.secondary(
                            compact: true,
                            onPressed: hasLog && !clearing ? clear : null,
                            icon: const Icon(
                              SolarIconsOutline.trashBinMinimalistic,
                              size: 16,
                            ),
                            label: const Text('清空日志'),
                          ),
                        ],
                      ),
                      children: [
                        if (loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (snapshot.hasError)
                          EmptyStateView(
                            icon: SolarIconsOutline.dangerCircle,
                            accentColor: colors.error,
                            title: '读取日志失败',
                            action: RetryRefreshButton(
                              tooltip: '重新读取',
                              onPressed: loading || clearing ? null : refresh,
                            ),
                            padding: const EdgeInsets.symmetric(
                              vertical: 28,
                              horizontal: 16,
                            ),
                          )
                        else if (log.isEmpty)
                          const EmptyStateView(
                            icon: SolarIconsOutline.checkCircle,
                            title: '暂无日志',
                            subtitle: '应用或播放出现错误时会记录在这里',
                            padding: EdgeInsets.symmetric(
                              vertical: 28,
                              horizontal: 16,
                            ),
                          )
                        else
                          _LogEntries(contents: log),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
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
    final entries = _parseEntries(contents);
    return Column(
      children: [
        for (var i = entries.length - 1; i >= 0; i--) ...[
          if (i < entries.length - 1)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Divider(height: 0.5, thickness: 0.5),
            ),
          _LogEntryTile(
            key: ValueKey('$i:${entries[i].title}:${entries[i].time}'),
            entry: entries[i],
            initiallyExpanded: i == entries.length - 1,
          ),
        ],
      ],
    );
  }
}

class _LogEntryTile extends StatefulWidget {
  const _LogEntryTile({
    super.key,
    required this.entry,
    this.initiallyExpanded = false,
  });
  final _LogEntry entry;
  final bool initiallyExpanded;

  @override
  State<_LogEntryTile> createState() => _LogEntryTileState();
}

class _LogEntryTileState extends State<_LogEntryTile> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppListRow(
          title: Text(widget.entry.title),
          subtitle: widget.entry.time == null ? null : Text(widget.entry.time!),
          onTap: () => setState(() => _expanded = !_expanded),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InsetGlassIconButton(
                tooltip: '复制此条日志',
                diameter: 32,
                target: const Size.square(36),
                icon: const Icon(
                  SolarIconsOutline.documentsMinimalistic,
                  size: 16,
                ),
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: widget.entry.raw),
                  );
                  if (context.mounted) {
                    GlobalNotifications.of(context).showMessage('日志已复制');
                  }
                },
              ),
              const SizedBox(width: 4),
              InsetGlassIconButton(
                tooltip: _expanded ? '收起日志详情' : '展开日志详情',
                diameter: 32,
                target: const Size.square(36),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    SolarIconsOutline.altArrowDown,
                    size: 16,
                    color: colors.onSurfaceVariant.withValues(alpha: .78),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: .045)
                    : Colors.black.withValues(alpha: .035),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.outlineVariant, width: 0.6),
              ),
              child: SelectableText(
                widget.entry.details,
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.55,
                  fontSize: 12,
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Consolas', 'Menlo'],
                  color: colors.onSurface,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
