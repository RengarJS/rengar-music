import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/usage_statement.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isIOS || Platform.isAndroid) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.rengar.music.playback',
      androidNotificationChannelName: '音乐播放',
      androidNotificationOngoing: true,
    );
  }
  runApp(const RengarApp());
}

class RengarApp extends StatefulWidget {
  const RengarApp({super.key, this.controller});
  final MusicController? controller;
  @override
  State<RengarApp> createState() => _RengarAppState();
}

class _RengarAppState extends State<RengarApp> {
  late final MusicController controller;
  final themeController = AppThemeController();
  @override
  void initState() {
    super.initState();
    controller = widget.controller ?? MusicController();
    themeController.load();
  }

  @override
  void dispose() {
    if (widget.controller == null) controller.dispose();
    themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) {
      final scheme = ColorScheme.fromSeed(
        seedColor: themeController.color.seed,
        brightness: brightness,
      );
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        chipTheme: const ChipThemeData(showCheckmark: false),
        scaffoldBackgroundColor: scheme.surface,
        fontFamily: '.AppleSystem',
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surface,
        ),
      );
    }

    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) => MaterialApp(
        title: 'Rengar Music',
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        themeMode: themeController.mode,
        home: UsageStatementGate(
          onAccepted: controller.initialize,
          child: MusicHome(
            controller: controller,
            themeController: themeController,
          ),
        ),
      ),
    );
  }
}
