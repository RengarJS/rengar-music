import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/home.dart';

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
  @override
  void initState() {
    super.initState();
    controller = widget.controller ?? MusicController();
    controller.initialize();
  }

  @override
  void dispose() {
    if (widget.controller == null) controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xff7563b8);
    ThemeData theme(Brightness brightness) {
      final dark = brightness == Brightness.dark;
      final scheme = ColorScheme.fromSeed(
        seedColor: seed,
        brightness: brightness,
        surface: dark ? const Color(0xff17151d) : const Color(0xfffaf9fc),
      );
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
        fontFamily: '.AppleSystem',
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surface,
        ),
      );
    }

    return MaterialApp(
      title: 'Rengar Music',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: MusicHome(controller: controller),
    );
  }
}
