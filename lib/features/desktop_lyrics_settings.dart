import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
          builder: (context, setState) => AlertDialog(
            title: const Text('左右错开距离'),
            content: TextFormField(
              initialValue: input,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              inputFormatters: [
                TextInputFormatter.withFunction(
                  (oldValue, newValue) =>
                      RegExp(r'^-?\d*$').hasMatch(newValue.text)
                      ? newValue
                      : oldValue,
                ),
              ],
              decoration: InputDecoration(
                labelText: '正数拉远，负数靠近',
                helperText: '输入 -100 到 200',
                errorText: error,
              ),
              onChanged: (value) => input = value,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () {
                  final value = int.tryParse(input);
                  if (value == null || value < -100 || value > 200) {
                    setState(() => error = '请输入 -100 到 200 之间的整数');
                    return;
                  }
                  Navigator.pop(context, value.toDouble());
                },
                child: const Text('确定'),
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
    var input = (value & 0xffffff)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    final result = await showDialog<int>(
      context: context,
      builder: (context) {
        String? error;
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final color in [
                      0xffffffff,
                      0xff000000,
                      0xff56caff,
                      0xff65dfb4,
                      0xffffd166,
                      0xffff7196,
                      0xffa88cff,
                    ])
                      InkWell(
                        onTap: () => Navigator.pop(context, color),
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Color(color),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: input,
                  onChanged: (value) => input = value,
                  maxLength: 7,
                  decoration: InputDecoration(
                    labelText: '自定义颜色',
                    prefixText: '#',
                    hintText: 'RRGGBB',
                    errorText: error,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () {
                  final text = input.trim().replaceFirst(RegExp(r'^#'), '');
                  final parsed = text.length == 6
                      ? int.tryParse(text, radix: 16)
                      : null;
                  if (parsed == null) {
                    setState(() => error = '请输入 6 位十六进制颜色');
                    return;
                  }
                  Navigator.pop(context, 0xff000000 | parsed);
                },
                child: const Text('确定'),
              ),
            ],
          ),
        );
      },
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lyrics,
    builder: (context, _) {
      final style = lyrics.style;
      Widget colorRow(String label, int value, ValueChanged<int> change) =>
          ListTile(
            title: Text(label),
            trailing: CircleAvatar(
              radius: 12,
              backgroundColor: Color(value),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            ),
            onTap: () => _chooseColor(context, label, value, change),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            title: const Text('桌面歌词'),
            subtitle: const Text('显示可拖动的桌面歌词窗口'),
            value: lyrics.visible,
            onChanged: (_) => lyrics.toggle(),
          ),
          ListTile(
            title: const Text('显示行数'),
            trailing: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('单行')),
                ButtonSegment(value: 2, label: Text('双行')),
              ],
              selected: {style.lineCount},
              onSelectionChanged: (value) =>
                  lyrics.updateStyle(style.copyWith(lineCount: value.first)),
            ),
          ),
          if (style.lineCount == 2) ...[
            SwitchListTile(
              title: const Text('左右交错布局'),
              subtitle: const Text('双行歌词交替显示在左侧和右侧'),
              value: style.alternatingLayout,
              onChanged: (value) =>
                  lyrics.updateStyle(style.copyWith(alternatingLayout: value)),
            ),
            if (style.alternatingLayout)
              ListTile(
                title: const Text('左右错开距离'),
                subtitle: Slider(
                  value: style.horizontalOffset,
                  min: -100,
                  max: 200,
                  divisions: 300,
                  label: style.horizontalOffset.round().toString(),
                  onChanged: (value) => lyrics.updateStyle(
                    style.copyWith(horizontalOffset: value),
                  ),
                ),
                trailing: TextButton(
                  onPressed: () =>
                      _chooseOffset(context, style.horizontalOffset),
                  child: Text('${style.horizontalOffset.round()}'),
                ),
              ),
          ],
          ListTile(
            title: const Text('字体大小'),
            subtitle: Slider(
              value: style.fontSize,
              min: 16,
              max: 48,
              divisions: 32,
              label: style.fontSize.round().toString(),
              onChanged: (value) =>
                  lyrics.updateStyle(style.copyWith(fontSize: value)),
            ),
            trailing: Text('${style.fontSize.round()}'),
          ),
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
          ListTile(
            title: const Text('背景不透明度'),
            subtitle: Slider(
              value: style.backgroundOpacity,
              min: 0,
              max: 1,
              divisions: 100,
              label: '${(style.backgroundOpacity * 100).round()}%',
              onChanged: (value) =>
                  lyrics.updateStyle(style.copyWith(backgroundOpacity: value)),
            ),
            trailing: Text('${(style.backgroundOpacity * 100).round()}%'),
          ),
        ],
      );
    },
  );
}
