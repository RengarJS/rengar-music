import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/features/global_notifications.dart';

class GlassSettingsPage extends StatelessWidget {
  const GlassSettingsPage({super.key});

  Future<void> save(BuildContext context) async {
    try {
      await GlassSettings.save();
    } catch (_) {
      if (context.mounted) {
        GlobalNotifications.of(context).showMessage('保存液态玻璃设置失败，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: GlassSettings.current,
    builder: (context, settings, _) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              if (constraints.maxHeight > 190)
                SizedBox(
                  height: (constraints.maxHeight * .22).clamp(54.0, 108.0),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const FittedBox(
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 48,
                              backgroundColor: Colors.orange,
                            ),
                            CircleAvatar(
                              radius: 42,
                              backgroundColor: Colors.indigo,
                            ),
                            CircleAvatar(
                              radius: 38,
                              backgroundColor: Colors.teal,
                            ),
                          ],
                        ),
                      ),
                      const AppGlass(
                        radius: 28,
                        child: SizedBox(width: double.infinity, height: 60),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    SwitchListTile(
                      title: const Text('启用液态玻璃'),
                      value: settings.enabled,
                      onChanged: (enabled) {
                        GlassSettings.current.value = GlassSettings(
                          enabled: enabled,
                          values: settings.values,
                        );
                        save(context);
                      },
                    ),
                    for (final p in GlassParameter.values) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(child: Text(p.label)),
                            Text(p.display(settings[p])),
                          ],
                        ),
                      ),
                      Slider(
                        key: ValueKey(p),
                        min: p.min.toDouble(),
                        max: p.max.toDouble(),
                        divisions: p.max - p.min,
                        value: settings[p].toDouble(),
                        label: p.display(settings[p]),
                        semanticFormatterCallback: (v) =>
                            '${p.label} ${p.display(v.round())}',
                        onChanged: !settings.enabled
                            ? null
                            : (v) {
                                GlassSettings.current.value = GlassSettings(
                                  values: {
                                    ...GlassSettings.current.value.values,
                                    p: v.round(),
                                  },
                                );
                              },
                        onChangeEnd: (_) => save(context),
                      ),
                    ],
                    Center(
                      child: TextButton(
                        onPressed: () {
                          GlassSettings.current.value = const GlassSettings();
                          save(context);
                        },
                        child: const Text('恢复默认'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
