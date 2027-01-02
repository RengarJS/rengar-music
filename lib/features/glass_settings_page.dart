import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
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
        GlobalNotifications.of(context).showMessage('保存磨砂质感设置失败，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    return ValueListenableBuilder<GlassSettings>(
      valueListenable: GlassSettings.current,
      builder: (context, settings, _) => LayoutBuilder(
        builder: (context, constraints) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            if (constraints.maxHeight > 190) ...[
              GlassCard(
                radius: 20,
                child: SizedBox(
                  height: (constraints.maxHeight * .24).clamp(96.0, 136.0),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: silk.isDark
                                ? [
                                    Color.lerp(
                                      const Color(0xff181722),
                                      silk.accent,
                                      0.18,
                                    )!,
                                    const Color(0xff201a28),
                                  ]
                                : [
                                    Color.lerp(
                                      const Color(0xfff4f1ec),
                                      silk.accent,
                                      0.12,
                                    )!,
                                    const Color(0xffece9f4),
                                  ],
                          ),
                        ),
                        child: const SizedBox.expand(),
                      ),
                      FittedBox(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _PreviewOrb(size: 86, color: silk.accent),
                            const SizedBox(width: 14),
                            const _PreviewOrb(
                              size: 76,
                              color: Color(0xff6b7de0),
                            ),
                            const SizedBox(width: 14),
                            const _PreviewOrb(
                              size: 70,
                              color: Color(0xff4db6ac),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: AppGlass(
                          radius: 20,
                          tint: silk.frostBg,
                          showRim: true,
                          child: SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: Center(
                              child: Text(
                                settings.enabled ? '毛玻璃质感预览' : '已切换为纯色表面',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: silk.label,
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
              footer: '毛玻璃仅作用于顶栏、浮层与播放器等悬浮控件，保持列表高速流畅。',
              children: [
                AppSwitchRow(
                  title: const Text('启用毛玻璃'),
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
                                    ? silk.label
                                    : silk.label.withValues(alpha: .42),
                              ),
                            ),
                          ),
                          Text(
                            '${settings.intensity}%',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: silk.accentText,
                              fontWeight: FontWeight.w700,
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
                            '毛玻璃强度 ${v.round()}%',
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
                            '轻透',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: silk.label2,
                            ),
                          ),
                          Text(
                            '浓磨砂',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: silk.label2,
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
