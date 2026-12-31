import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return ValueListenableBuilder(
      valueListenable: GlassSettings.current,
      builder: (context, settings, _) => LayoutBuilder(
        builder: (context, constraints) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            if (constraints.maxHeight > 190) ...[
              GlassCard(
                radius: 20,
                child: SizedBox(
                  height: (constraints.maxHeight * .22).clamp(84.0, 126.0),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: dark
                                ? const [Color(0xff1e2436), Color(0xff2b1e2e)]
                                : const [Color(0xffe7eefc), Color(0xfff7e8f0)],
                          ),
                        ),
                        child: const SizedBox.expand(),
                      ),
                      const FittedBox(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _PreviewOrb(size: 86, color: Color(0xffe88d5a)),
                            SizedBox(width: 12),
                            _PreviewOrb(size: 76, color: Color(0xff6b7de0)),
                            SizedBox(width: 12),
                            _PreviewOrb(size: 70, color: Color(0xff4db6ac)),
                          ],
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24),
                        child: AppGlass(
                          radius: 24,
                          child: SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: Center(
                              child: Text(
                                '液态玻璃预览',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            AppSection(
              children: [
                AppSwitchRow(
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
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '通透度与磨砂',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: settings.enabled
                                    ? scheme.onSurface
                                    : scheme.onSurface.withValues(alpha: .42),
                              ),
                            ),
                          ),
                          Text(
                            '${settings.intensity}%',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      AppSlider(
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
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '通透',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '磨砂',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Center(
              child: GlassButton.secondary(
                compact: true,
                onPressed: () {
                  GlassSettings.current.value = const GlassSettings();
                  save(context);
                },
                label: const Text('恢复默认'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewOrb extends StatelessWidget {
  const _PreviewOrb({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
