import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/source_import_dialogs.dart';

class OfficialDataPage extends StatefulWidget {
  const OfficialDataPage({super.key, required this.music});
  final MusicController music;
  @override
  State<OfficialDataPage> createState() => _OfficialDataPageState();
}

class _OfficialDataPageState extends State<OfficialDataPage> {
  bool busy = false;
  String? message;
  Future<bool> confirm(String title, String action, {String? content}) async =>
      mounted &&
      await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(title),
              content: content == null
                  ? null
                  : SingleChildScrollView(child: Text(content)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(action),
                ),
              ],
            ),
          ) ==
          true;

  Future<bool> confirmPlugin(
    MusicSource next,
    MusicSource? current, {
    bool updating = false,
  }) => confirm(
    updating
        ? '发现数据插件更新'
        : current == null
        ? '导入数据插件？'
        : '替换数据插件？',
    updating
        ? '更新'
        : current == null
        ? '导入'
        : '替换',
    content:
        '${next.name}（${next.pluginId}）\n'
        '${current == null ? '版本：${next.version}' : '当前版本：${current.version}\n新版本：${next.version}'}'
        '\n\n插件会运行 JavaScript 并发起网络请求，请只安装信任的插件。',
  );

  Future<void> importData() async {
    final remote = await showDialog<bool>(
      context: context,
      builder: (_) => const SourceImportChoiceDialog(name: '数据插件'),
    );
    if (!mounted || remote == null) return;
    String? url;
    if (remote) {
      url = await showDialog<String>(
        context: context,
        builder: (_) => const RemoteSourceImportDialog(name: '数据插件'),
      );
      if (!mounted || url == null) return;
    }
    await run(() async {
      final result = await widget.music.importData(
        url: url,
        confirm: confirmPlugin,
      );
      return switch (result) {
        SourceImportResult.imported => '数据插件已导入',
        SourceImportResult.replaced => '数据插件已替换',
        SourceImportResult.sameVersion => '该版本数据插件已导入',
        SourceImportResult.cancelled => null,
      };
    });
  }

  Future<void> run(Future<String?> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      message = await action();
    } on FormatException catch (e) {
      message = e.message;
    } catch (_) {
      message = '操作失败，请检查网络和本地存储后重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final plugin = music.officialData;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.extension_outlined),
                title: Text('官方数据插件'),
                subtitle: Text('补充当前音源缺少的搜索和发现功能，歌词为空或获取失败时也会尝试补充。播放歌曲仍需导入音源。'),
              ),
              if (plugin != null) ...[
                SwitchListTile(
                  title: const Text('启用插件'),
                  value: music.enabledData != null,
                  onChanged: busy
                      ? null
                      : (value) => run(() async {
                          await music.enableData(value);
                          return null;
                        }),
                ),
                ListTile(
                  title: Text(plugin.name),
                  subtitle: Text(
                    [
                      plugin.version,
                      if (plugin.author.isNotEmpty) plugin.author,
                    ].join(' · '),
                  ),
                ),
                ListTile(
                  title: const Text('支持平台'),
                  subtitle: Text(plugin.platforms.map((p) => p.name).join('、')),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: const Text('导入数据插件'),
                onTap: busy ? null : importData,
              ),
              if (plugin != null)
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: const Text('检查更新'),
                  onTap: busy
                      ? null
                      : () => run(() async {
                          final result = await music.updateData(
                            confirm: (next) =>
                                confirmPlugin(next, plugin, updating: true),
                          );
                          return result == SourceUpdateResult.updated
                              ? '数据插件已更新'
                              : result == SourceUpdateResult.upToDate
                              ? '已是最新版本'
                              : null;
                        }),
                ),
              if (plugin != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('卸载插件'),
                  onTap: busy
                      ? null
                      : () => run(() async {
                          if (!await confirm('卸载官方数据插件？', '卸载')) return null;
                          await music.uninstallData();
                          return '已卸载';
                        }),
                ),
            ],
          ),
        ),
        if (message != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(message!)),
      ],
    );
  }
}
