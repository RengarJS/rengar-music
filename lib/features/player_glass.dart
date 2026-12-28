import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/player_blur.dart';

class PlayerGlass extends StatelessWidget {
  const PlayerGlass({super.key, required this.blur, required this.child});
  final int blur;
  final Widget child;

  @override
  Widget build(BuildContext context) => glass.AdaptiveGlass(
    shape: const glass.LiquidRoundedSuperellipse(borderRadius: 22),
    quality: glass.GlassQuality.premium,
    settings: glass.LiquidGlassSettings(blur: blur.toDouble(), thickness: 16),
    child: child,
  );
}

Future<int?> choosePlayerBlur(BuildContext context) {
  var blur = PlayerBlur.value.value;
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        scrollable: true,
        title: const Text('迷你播放器模糊强度'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 88,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          CircleAvatar(
                            radius: 34,
                            backgroundColor: Colors.orange,
                          ),
                          CircleAvatar(
                            radius: 30,
                            backgroundColor: Colors.indigo,
                          ),
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: Colors.teal,
                          ),
                        ],
                      ),
                    ),
                    PlayerGlass(
                      blur: blur,
                      child: const SizedBox(width: double.infinity, height: 54),
                    ),
                  ],
                ),
              ),
              Slider(
                value: blur.toDouble(),
                max: PlayerBlur.max.toDouble(),
                divisions: PlayerBlur.max,
                label: '$blur',
                onChanged: (v) => update(() => blur = v.round()),
              ),
              Text(blur == 0 ? '无模糊' : '模糊强度 $blur'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => update(() => blur = PlayerBlur.initial),
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, blur),
            child: const Text('确定'),
          ),
        ],
      ),
    ),
  );
}
