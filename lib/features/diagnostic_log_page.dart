import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/features/global_notifications.dart';

class DiagnosticLogPage extends StatefulWidget {
  const DiagnosticLogPage({super.key});

  @override
  State<DiagnosticLogPage> createState() => _DiagnosticLogPageState();
}

class _DiagnosticLogPageState extends State<DiagnosticLogPage> {
  late Future<String> contents = DiagnosticLog.instance.read();

  void refresh() => setState(() => contents = DiagnosticLog.instance.read());

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: contents,
    builder: (context, snapshot) {
      final log = snapshot.data ?? '';
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          const Text('日志保存在本机，记录应用和播放错误。复制前请检查内容，日志可能包含歌曲、音源和设备信息。'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: log.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: log));
                        if (context.mounted) {
                          GlobalNotifications.of(context).showMessage('日志已复制');
                        }
                      },
                icon: const Icon(Icons.copy),
                label: const Text('复制日志'),
              ),
              OutlinedButton.icon(
                onPressed: refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('刷新'),
              ),
              OutlinedButton.icon(
                onPressed: log.isEmpty
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('清空日志？'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('取消'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('清空'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) {
                          await DiagnosticLog.instance.clear();
                          if (mounted) refresh();
                        }
                      },
                icon: const Icon(Icons.delete_outline),
                label: const Text('清空日志'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (snapshot.hasError)
            const Text('读取日志失败，请重试')
          else if (!snapshot.hasData)
            const Center(child: CircularProgressIndicator())
          else if (log.isEmpty)
            const Text('暂无日志')
          else
            SelectableText(log),
        ],
      );
    },
  );
}
