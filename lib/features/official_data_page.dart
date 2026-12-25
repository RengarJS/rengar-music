import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';

class OfficialDataPage extends StatefulWidget {
  const OfficialDataPage({super.key, required this.music});
  final MusicController music;
  @override
  State<OfficialDataPage> createState() => _OfficialDataPageState();
}

class _OfficialDataPageState extends State<OfficialDataPage> {
  bool busy = false;
  String? message;
  Future<bool> confirm(String title, String action) async =>
      mounted &&
      await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(title),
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
                leading: Icon(
                  plugin == null
                      ? Icons.download_rounded
                      : Icons.refresh_rounded,
                ),
                title: Text(plugin == null ? '下载安装' : '检查更新'),
                onTap: busy
                    ? null
                    : () => run(
                        () => music.installData(
                          (next) => confirm('更新至 ${next.version}？', '更新'),
                        ),
                      ),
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
