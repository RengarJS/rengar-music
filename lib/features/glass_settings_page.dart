import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/settings_action.dart';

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
      builder: (context, settings, _) => ListView(
        padding: settingsPagePadding(context),
        children: [
          _FrostPreviewStage(enabled: settings.enabled),
          const SizedBox(height: 18),
          AppSection(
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
              Opacity(
                opacity: settings.enabled ? 1 : 0.45,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '通透度与磨砂',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontSize: 14.8,
                                fontWeight: FontWeight.w600,
                                color: silk.label,
                              ),
                            ),
                          ),
                          Text(
                            '${settings.intensity}%',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 13.5,
                              color: silk.accentText,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      AppSlider(
                        max: 100,
                        value: settings.intensity.toDouble(),
                        semanticFormatterCallback: (v) => '磨砂强度 ${v.round()}%',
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final label in const ['通透', '磨砂'])
                            Text(
                              label,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11.8,
                                color: silk.label2,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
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
    );
  }
}

/// Live preview matching H5 `.frost-preview-stage`: three colored orbs beneath
/// a frosted bar rendered with the current global glass settings.
class _FrostPreviewStage extends StatelessWidget {
  const _FrostPreviewStage({required this.enabled});
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: silk.separator, width: 0.6),
          gradient: LinearGradient(
            begin: const Alignment(-1, -0.6),
            end: const Alignment(1, 0.6),
            colors: [silk.bgSecondary, silk.bgCell, silk.bgSecondary],
          ),
        ),
        child: SizedBox(
          height: 126,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              return Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    top: -16,
                    left: w * 0.14,
                    child: const _PreviewOrb(
                      size: 92,
                      color: Color(0xffe88d5a),
                    ),
                  ),
                  Positioned(
                    bottom: -28,
                    left: w * 0.45,
                    child: const _PreviewOrb(
                      size: 110,
                      color: Color(0xff6b7de0),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: w * 0.14,
                    child: const _PreviewOrb(
                      size: 88,
                      color: Color(0xff4db6ac),
                    ),
                  ),
                  SizedBox(
                    width: (w * 0.82).clamp(0.0, 320.0),
                    height: 54,
                    child: AppGlass(
                      radius: 20,
                      tint: silk.frostBg,
                      showRim: true,
                      child: Center(
                        child: Text(
                          '毛玻璃效果预览',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: silk.label,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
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
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color.withValues(alpha: 0.85),
    ),
  );
}
