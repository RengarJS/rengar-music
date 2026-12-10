import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:rengar_music/core/app_errors.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';
import 'package:rengar_music/core/ios_audio_handler.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/quality_display.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/macos_menu_bar.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/windows_title_bar.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:rengar_music/features/startup_screen.dart';
import 'package:rengar_music/features/app_bar_back_button.dart';

const _windowChromeChannel = MethodChannel('rengar_music/window_chrome');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppErrors.report(
      details.exception,
      stack: details.stack,
      context: details.library,
    );
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    AppErrors.report(error, stack: stack, context: '未捕获的异步错误');
    return true;
  };
  ErrorWidget.builder = (_) => const SizedBox.shrink();
  runApp(const _StartupApp());
}

Future<void> _initializeAudio() async {
  if (Platform.isIOS || Platform.isAndroid) {
    iosAudioHandler = await AudioService.init(
      builder: IosAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.rengar.music.playback',
        androidNotificationChannelName: '音乐播放',
        androidNotificationOngoing: true,
      ),
    );
  }
  await audioMixing.load();
}

class _StartupApp extends StatefulWidget {
  const _StartupApp();

  @override
  State<_StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<_StartupApp> {
  late Future<AppDeviceInfo> initialization = _initialize();
  final notifications = GlobalNotificationController();

  @override
  void dispose() {
    unawaited(CeruRuntime.disposePrewarmed());
    notifications.dispose();
    super.dispose();
  }

  Future<AppDeviceInfo> _initialize() async {
    try {
      unawaited(CeruRuntime.prewarm());
      final deviceInfo = await AppDeviceInfo.load();
      await _initializeAudio();
      return deviceInfo;
    } catch (error, stack) {
      AppErrors.report(error, stack: stack, context: '应用初始化');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) notifications.showMessage(error.toString());
      });
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppDeviceInfo>(
    future: initialization,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Center(
                  child: IconButton(
                    tooltip: '重新启动',
                    icon: const Icon(Icons.refresh),
                    onPressed: () => setState(() {
                      initialization = _initialize();
                    }),
                  ),
                ),
                GlobalNotificationView(controller: notifications),
              ],
            ),
          ),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return MaterialApp(
          darkTheme: ThemeData.dark(),
          home: const StartupScreen(),
        );
      }
      return RengarApp(deviceInfo: snapshot.requireData);
    },
  );
}

class RengarApp extends StatelessWidget {
  const RengarApp({
    super.key,
    this.controller,
    this.deviceInfo,
    this.appUpdateService,
  });
  final MusicController? controller;
  final AppDeviceInfo? deviceInfo;
  final AppUpdateService? appUpdateService;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      if (deviceInfo != null) deviceInfoProvider.overrideWithValue(deviceInfo!),
      if (controller != null)
        musicControllerOverrideProvider.overrideWithValue(controller),
      if (appUpdateService != null)
        appUpdateServiceProvider.overrideWithValue(appUpdateService!),
    ],
    child: const _RengarAppContent(),
  );
}

class _RengarAppContent extends ConsumerStatefulWidget {
  const _RengarAppContent();

  @override
  ConsumerState<_RengarAppContent> createState() => _RengarAppContentState();
}

class _RengarAppContentState extends ConsumerState<_RengarAppContent>
    with WidgetsBindingObserver {
  final navigatorKey = GlobalKey<NavigatorState>();
  DesktopCloseController? desktopClose;
  final themeController = AppThemeController();
  final notifications = GlobalNotificationController();
  Future<void>? initialization;
  MacosMenuBar? menuBar;
  DesktopLyrics? desktopLyrics;
  StreamSubscription<String>? pluginErrors;
  StreamSubscription<String>? appErrors;
  StreamSubscription<({String unavailable, String selected, String source})>?
  qualitySwitches;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeController.addListener(_syncWindowsCaption);
    _syncWindowsCaption();
    final device = ref.read(deviceInfoProvider);
    if (device.isPc && (Platform.isWindows || Platform.isMacOS)) {
      desktopClose = DesktopCloseController(navigatorKey)..start();
    }
    if (device.isPc && (Platform.isMacOS || Platform.isWindows)) {
      desktopLyrics = DesktopLyrics(ref.read(musicControllerProvider))
        ..start()
        ..load();
    }
    if (Platform.isMacOS || Platform.isWindows) {
      menuBar = MacosMenuBar(
        ref.read(musicControllerProvider),
        desktopLyrics: desktopLyrics,
        channel: Platform.isWindows
            ? const MethodChannel('rengar_music/windows_tray')
            : null,
      )..start();
    }
    pluginErrors = CeruRuntime.errors.listen(notifications.showMessage);
    appErrors = AppErrors.stream.listen(notifications.showMessage);
    qualitySwitches = ref.read(musicControllerProvider).qualitySwitches.listen((
      change,
    ) {
      notifications.showMessage(
        '${getQualityDisplayName(change.unavailable, platformId: change.source)}音质不可用，已自动切换成${getQualityDisplayName(change.selected, platformId: change.source)}',
      );
    });
    themeController.load();
  }

  void _syncWindowsCaption() {
    if (!Platform.isWindows) return;
    final brightness = switch (themeController.mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
    };
    final scheme = buildAppTheme(themeController.color, brightness).colorScheme;
    unawaited(
      _windowChromeChannel
          .invokeMethod<void>('setCaptionStyle', {
            'surfaceColor': scheme.surface.toARGB32(),
            'textColor': scheme.onSurface.toARGB32(),
            'isDark': brightness == Brightness.dark,
          })
          .catchError((_) {}),
    );
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    _syncWindowsCaption();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    themeController.removeListener(_syncWindowsCaption);
    menuBar?.dispose();
    desktopClose?.dispose();
    desktopLyrics?.dispose();
    pluginErrors?.cancel();
    appErrors?.cancel();
    qualitySwitches?.cancel();
    notifications.dispose();
    themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final device = ref.watch(deviceInfoProvider);
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) => MaterialApp(
        navigatorKey: navigatorKey,
        title: 'RengarMusic',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(themeController.color, Brightness.light),
        darkTheme: buildAppTheme(themeController.color, Brightness.dark),
        themeMode: themeController.mode,
        builder: (context, child) => DesktopLyricsScope(
          controller: desktopLyrics,
          child: BackTooltipPolicy(
            hideTooltip: device.isPad || device.isPc,
            child: GlobalNotifications(
              controller: notifications,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: Stack(
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: playerSheetVisible,
                      builder: (context, playerVisible, child) => Padding(
                        padding: EdgeInsets.only(
                          top: playerVisible
                              ? 0
                              : switch (device.operatingSystem) {
                                  'macos' => 28,
                                  'windows' => 32,
                                  _ => 0,
                                },
                        ),
                        child: child,
                      ),
                      child: Stack(
                        children: [
                          ?child,
                          GlobalNotificationView(controller: notifications),
                        ],
                      ),
                    ),
                    if (device.operatingSystem == 'windows')
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: WindowsTitleBar(
                          controlsVisible: playerWindowControlsVisible,
                          onPointerActivity: () {
                            if (playerSheetVisible.value) {
                              playerWindowPointerActivity.value++;
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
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
