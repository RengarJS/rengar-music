import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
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
                          intensity: settings.intensity,
                        );
                        save(context);
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: glass.GlassSlider(
                        activeColor: const Color(0xFF007AFF),
                        trackHeight: 7,
                        thumbRadius: 16,
                        max: 100,
                        value: settings.intensity.toDouble(),
                        semanticFormatterCallback: (v) =>
                            '液态玻璃强度 ${v.round()}%',
                        onChanged: settings.enabled
                            ? (v) {
                                final intensity = v.round();
                                if (intensity !=
                                    GlassSettings.current.value.intensity) {
                                  GlassSettings.current.value =
                                      GlassSettings.fromIntensity(intensity);
                                }
                              }
                            : null,
                        onChangeEnd: (_) => save(context),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [Text('通透'), Text('磨砂')],
                      ),
                    ),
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
