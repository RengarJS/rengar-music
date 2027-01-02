import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/mobile_pickers.dart';

class PlayerOrientationButton extends StatefulWidget {
  const PlayerOrientationButton({super.key});

  @override
  State<PlayerOrientationButton> createState() =>
      _PlayerOrientationButtonState();
}

class _PlayerOrientationButtonState extends State<PlayerOrientationButton> {
  bool changed = false;

  @override
  void dispose() {
    if (changed) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isMobileDevice(context)) return const SizedBox.shrink();
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return InsetGlassIconButton(
      tooltip: landscape ? '切换到竖屏' : '切换到横屏',
      icon: Icon(
        landscape ? Icons.stay_current_portrait : Icons.screen_rotation,
        size: 21,
        color: Colors.white,
      ),
      onPressed: () async {
        changed = true;
        await SystemChrome.setPreferredOrientations(
          landscape
              ? const [DeviceOrientation.portraitUp]
              : const [
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ],
        );
      },
    );
  }
}
