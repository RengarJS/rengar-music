import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';

import '../core/app_theme.dart';
import '../core/desktop_lyrics.dart';

class DesktopLyricsSettings extends StatelessWidget {
  const DesktopLyricsSettings({super.key, required this.lyrics});
  final DesktopLyrics lyrics;

  Future<void> _chooseOffset(BuildContext context, double value) async {
    var input = value.round().toString();
    final result = await showDialog<double>(
      context: context,
      builder: (context) {
        String? error;
        return StatefulBuilder(
          builder: (context, setState) => GlassAlertDialog(
            title: const Text('左右错开距离'),
            content: TextFormField(
              initialValue: input,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              inputFormatters: [
                TextInputFormatter.withFunction(
                  (oldValue, newValue) =>
                      RegExp(r'^[+-]?\d*$').hasMatch(newValue.text)
                      ? newValue
                      : oldValue,
                ),
              ],
              decoration: InputDecoration(
                labelText: '窗口宽度百分比（0 为居中）',
                helperText: '输入 -50 到 50，0 为居中',
                suffixText: '%',
                errorText: error,
              ),
              onChanged: (value) => input = value,
            ),
            actions: [
              GlassButton.ghost(
                onPressed: () => Navigator.pop(context),
                label: const Text('取消'),
              ),
              GlassButton.primary(
                onPressed: () {
                  final value = int.tryParse(input);
                  if (value == null || value < -50 || value > 50) {
                    setState(() => error = '请输入 -50 到 50 之间的整数');
                    return;
                  }
                  Navigator.pop(context, value.toDouble());
                },
                label: const Text('确定'),
              ),
            ],
          ),
        );
      },
    );
    if (result != null) {
      lyrics.updateStyle(lyrics.style.copyWith(horizontalOffset: result));
    }
  }

  Future<void> _chooseColor(
    BuildContext context,
    String title,
    int value,
    ValueChanged<int> onChanged,
  ) async {
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _LyricsColorDialog(title: title, value: value),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lyrics,
    builder: (context, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final style = lyrics.style;
      String formatOffset(double value) {
        final offset = value.round();
        return '${offset > 0 ? '+' : ''}$offset%';
      }

      Widget colorRow(String label, int value, ValueChanged<int> change) =>
          AppListRow(
            title: Text(label),
            trailing: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Color(value),
                shape: BoxShape.circle,
                border: Border.all(
                  color: context.silk.separatorStrong,
                  width: 1.5,
                ),
              ),
            ),
            showChevron: true,
            onTap: () => _chooseColor(context, label, value, change),
          );

      Widget sliderRow({
        required String title,
        required Widget trailing,
        required double value,
        required double min,
        required double max,
        required int divisions,
        required String label,
        required ValueChanged<double> onChanged,
      }) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                trailing,
              ],
            ),
            const SizedBox(height: 6),
            AppSlider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              label: label,
              onChanged: onChanged,
            ),
          ],
        ),
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 112),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: theme.colorScheme.outlineVariant,
                width: 0.6,
              ),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xff1b1d28), Color(0xff101118)],
              ),
            ),
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: Color(
                    style.backgroundColor,
                  ).withValues(alpha: style.backgroundOpacity.clamp(0.0, 1.0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: style.lineCount == 2
                          ? Alignment(
                              (-style.horizontalOffset / 50).clamp(-1.0, 1.0),
                              0,
                            )
                          : Alignment.center,
                      child: Text(
                        '窗外的麻雀 在电线杆上多嘴',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: style.fontSize.clamp(14.0, 34.0),
                          fontWeight: FontWeight.w800,
                          height: 1.32,
                          color: Color(style.highlightColor),
                          shadows: const [
                            Shadow(
                              color: Color(0x73000000),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (style.lineCount == 2) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment(
                          (style.horizontalOffset / 50).clamp(-1.0, 1.0),
                          0,
                        ),
                        child: Text(
                          '你说这一句 很有夏天的感觉',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: (style.fontSize - 5).clamp(14.0, 26.0),
                            fontWeight: FontWeight.w800,
                            height: 1.32,
                            color: Color(style.textColor)
                                .withValues(alpha: 0.86),
                            shadows: const [
                              Shadow(
                                color: Color(0x73000000),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          AppSection(
            title: '窗口控制',
            children: [
              AppSwitchRow(
                title: const Text('桌面歌词'),
                subtitle: const Text('显示可拖动的桌面歌词窗口'),
                value: lyrics.visible,
                onChanged: (_) => lyrics.toggle(),
              ),
              AppSwitchRow(
                title: const Text('锁定桌面歌词'),
                value: style.locked,
                onChanged: (value) =>
                    lyrics.updateStyle(style.copyWith(locked: value)),
              ),
            ],
          ),
          const SizedBox(height: 18),
          AppSection(
            title: '排版与大小',
            children: [
              AppListRow(
                title: const Text('显示行数'),
                trailing: AppSegmentedControl<int>(
                  options: const [
                    (value: 1, label: '单行'),
                    (value: 2, label: '双行'),
                  ],
                  selected: style.lineCount,
                  onChanged: (value) =>
                      lyrics.updateStyle(style.copyWith(lineCount: value)),
                ),
              ),
              if (style.lineCount == 2)
                sliderRow(
                  title: '左右错开距离',
                  value: style.horizontalOffset,
                  min: -50,
                  max: 50,
                  divisions: 100,
                  label: formatOffset(style.horizontalOffset),
                  onChanged: (value) => lyrics.updateStyle(
                    style.copyWith(horizontalOffset: value),
                  ),
                  trailing: GlassButton.secondary(
                    compact: true,
                    onPressed: () =>
                        _chooseOffset(context, style.horizontalOffset),
                    label: Text(formatOffset(style.horizontalOffset)),
                  ),
                ),
              sliderRow(
                title: '字体大小',
                value: style.fontSize,
                min: 16,
                max: 48,
                divisions: 32,
                label: style.fontSize.round().toString(),
                onChanged: (value) =>
                    lyrics.updateStyle(style.copyWith(fontSize: value)),
                trailing: Text(
                  '${style.fontSize.round()}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          AppSection(
            title: '颜色与外观',
            children: [
              colorRow(
                '字体颜色',
                style.textColor,
                (value) =>
                    lyrics.updateStyle(lyrics.style.copyWith(textColor: value)),
              ),
              colorRow(
                '进度颜色',
                style.highlightColor,
                (value) => lyrics.updateStyle(
                  lyrics.style.copyWith(highlightColor: value),
                ),
              ),
              colorRow(
                '背景颜色',
                style.backgroundColor,
                (value) => lyrics.updateStyle(
                  lyrics.style.copyWith(backgroundColor: value),
                ),
              ),
              sliderRow(
                title: '背景不透明度',
                value: style.backgroundOpacity,
                min: 0,
                max: 1,
                divisions: 100,
                label: '${(style.backgroundOpacity * 100).round()}%',
                onChanged: (value) => lyrics.updateStyle(
                  style.copyWith(backgroundOpacity: value),
                ),
                trailing: Text(
                  '${(style.backgroundOpacity * 100).round()}%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: GlassButton.secondary(
              compact: true,
              onPressed: lyrics.resetToDefaults,
              icon: const Icon(SolarIconsOutline.restart, size: 17),
              label: const Text('恢复默认设置'),
            ),
          ),
        ],
      );
    },
  );
}

class _LyricsColorDialog extends StatefulWidget {
  const _LyricsColorDialog({required this.title, required this.value});

  final String title;
  final int value;

  @override
  State<_LyricsColorDialog> createState() => _LyricsColorDialogState();
}

class _LyricsColorDialogState extends State<_LyricsColorDialog> {
  static final _presets = {
    for (final theme in AppThemeColor.values) theme.label: theme.seed,
    '白色': Colors.white,
    '黑色': Colors.black,
  };

  static String _hex(int value) =>
      '#${(value & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  late final _input = TextEditingController(text: _hex(widget.value));
  String? _error;
  Color? _hovered;

  int? get _selected {
    final text = _input.text.trim();
    if (!RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(text)) return null;
    return 0xff000000 | int.parse(text.replaceFirst('#', ''), radix: 16);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _apply() {
    final value = _selected;
    if (value == null) {
      setState(() => _error = '请输入 6 位十六进制颜色');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return GlassAlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 14,
              children: [
                for (final group in [
                  _presets.entries.take(5),
                  _presets.entries.skip(5),
                ])
                  Wrap(
                    spacing: 8,
                    runSpacing: 14,
                    children: [
                      for (final entry in group)
                        _swatch(
                          entry.key,
                          entry.value,
                          selected == entry.value.toARGB32(),
                        ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _input,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _apply(),
              decoration: InputDecoration(
                labelText: '自定义颜色',
                hintText: '#RRGGBB',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        GlassButton.ghost(
          onPressed: () => Navigator.pop(context),
          label: const Text('取消'),
        ),
        GlassButton.primary(onPressed: _apply, label: const Text('确定')),
      ],
    );
  }

  Widget _swatch(String name, Color color, bool selected) {
    final silk = context.silk;
    return Semantics(
      selected: selected,
      button: true,
      child: Tooltip(
        message: name,
        child: InkWell(
          customBorder: const CircleBorder(),
          onHover: (hover) => setState(() => _hovered = hover ? color : null),
          onTap: () => setState(() {
            _input.text = _hex(color.toARGB32());
            _error = null;
          }),
          child: AnimatedScale(
            duration: const Duration(milliseconds: 160),
            scale: selected
                ? 1.1
                : _hovered == color
                ? 1.12
                : 1,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(color: silk.separatorStrong, width: 1.5),
                boxShadow: selected
                    ? [
                        BoxShadow(color: silk.accent, spreadRadius: 4),
                        BoxShadow(color: silk.bgCell, spreadRadius: 2),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
