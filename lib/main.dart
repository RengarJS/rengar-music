import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:audio_service/audio_service.dart';
import 'package:rengar_music/core/ios_audio_handler.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/quality_display.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:rengar_music/features/startup_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _StartupApp());
}

Future<void> _initializeAudio() async {
  if (Platform.isIOS) {
    iosAudioHandler = await AudioService.init(
      builder: IosAudioHandler.new,
      config: const AudioServiceConfig(),
    );
  } else if (Platform.isAndroid) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.rengar.music.playback',
      androidNotificationChannelName: '音乐播放',
      androidNotificationOngoing: true,
    );
  }
}

class _StartupApp extends StatefulWidget {
  const _StartupApp();

  @override
  State<_StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<_StartupApp> {
  late Future<void> initialization = _initializeAudio();

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: initialization,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return MaterialApp(
          home: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('启动失败，请重试。'),
                  TextButton(
                    onPressed: () => setState(() {
                      initialization = _initializeAudio();
                    }),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const MaterialApp(home: StartupScreen());
      }
      return const RengarApp();
    },
  );
}

class RengarApp extends StatelessWidget {
  const RengarApp({super.key, this.controller});
  final MusicController? controller;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      if (controller != null)
        musicControllerOverrideProvider.overrideWithValue(controller),
    ],
    child: const _RengarAppContent(),
  );
}

class _RengarAppContent extends ConsumerStatefulWidget {
  const _RengarAppContent();

  @override
  ConsumerState<_RengarAppContent> createState() => _RengarAppContentState();
}

class _RengarAppContentState extends ConsumerState<_RengarAppContent> {
  final themeController = AppThemeController();
  final notifications = GlobalNotificationController();
  Future<void>? initialization;
  StreamSubscription<String>? pluginErrors;
  StreamSubscription<({String unavailable, String selected, String source})>?
  qualitySwitches;
  @override
  void initState() {
    super.initState();
    pluginErrors = CeruRuntime.errors.listen(notifications.showMessage);
    qualitySwitches = ref.read(musicControllerProvider).qualitySwitches.listen((
      change,
    ) {
      notifications.showMessage(
        '${getQualityDisplayName(change.unavailable, platformId: change.source)}音质不可用，已自动切换成${getQualityDisplayName(change.selected, platformId: change.source)}',
      );
    });
    themeController.load();
  }

  @override
  void dispose() {
    pluginErrors?.cancel();
    qualitySwitches?.cancel();
    notifications.dispose();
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
        builder: (context, child) => GlobalNotifications(
          controller: notifications,
          child: Stack(
            children: [
              ?child,
              GlobalNotificationView(controller: notifications),
            ],
          ),
        ),
        home: UsageStatementGate(
          onAccepted: () =>
              initialization = ref.read(musicControllerProvider).initialize(),
          child: MusicHome(
            themeController: themeController,
            startupInitialization: () => initialization,
          ),
        ),
      ),
    );
  }
}
