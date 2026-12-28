import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shown while the app's startup work is in progress.
class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? const [Color(0xff191820), Color(0xff252633)]
                  : const [Color(0xfffaf9fd), Color(0xffedeefa)],
            ),
          ),
          child: SizedBox.expand(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(24)),
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: 112,
                      height: 112,
                      gaplessPlayback: true,
                    ),
                  ),
                  const SizedBox(height: 30),
                  SizedBox(
                    width: 132,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(4)),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        color: isDark
                            ? const Color(0xffc8bced)
                            : const Color(0xff7563b8),
                        backgroundColor: isDark
                            ? const Color(0xff474253)
                            : const Color(0xffe0dceb),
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
