import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';

/// Shown while the app's startup work is in progress.
class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final isDark = silk.isDark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: silk.bg,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.35),
              radius: 1.15,
              colors: [silk.ambientWashColor, silk.bg],
              stops: const [0.0, 0.78],
            ),
          ),
          child: SizedBox.expand(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.all(Radius.circular(26)),
                      boxShadow: [
                        BoxShadow(
                          color: silk.accentGlow.withValues(alpha: 0.30),
                          blurRadius: 32,
                          spreadRadius: -4,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(26)),
                      child: Image.asset(
                        'assets/app_icon.png',
                        width: 108,
                        height: 108,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: 132,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(
                        Radius.circular(999),
                      ),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        color: silk.accent,
                        backgroundColor: silk.fill,
                        semanticsLabel: '正在启动',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
