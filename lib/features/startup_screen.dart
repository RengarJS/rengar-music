import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shown while the app's startup work is in progress.
class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xff9387bf), Color(0xff596392)],
              ),
            ),
            child: SizedBox.expand(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(24)),
                      child: Image(
                        image: AssetImage('assets/app_icon.png'),
                        width: 112,
                        height: 112,
                      ),
                    ),
                    SizedBox(height: 30),
                    SizedBox(
                      width: 132,
                      child: ClipRRect(
                        borderRadius: BorderRadius.all(Radius.circular(4)),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          color: Colors.white,
                          backgroundColor: Color(0x55ffffff),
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
