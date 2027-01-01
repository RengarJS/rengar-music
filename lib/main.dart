import 'package:rengar_music/core/glass_settings.dart';

import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/app_errors.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/core/ios_audio_handler.dart';
import 'package:rengar_music/core/carplay.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/plugin_webview.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/macos_menu_bar.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/source_import_dialogs.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/desktop_title_bar.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:rengar_music/features/startup_screen.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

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
  runApp(const RengarApp.startup());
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

class RengarApp extends StatefulWidget {
  const RengarApp({
    super.key,
    this.controller,
    this.deviceInfo,
    this.appUpdateService,
  }) : _startup = false;

  const RengarApp.startup({super.key})
    : controller = null,
      deviceInfo = null,
      appUpdateService = null,
      _startup = true;

  final MusicController? controller;
  final AppDeviceInfo? deviceInfo;
  final AppUpdateService? appUpdateService;
  final bool _startup;

  @override
  State<RengarApp> createState() => _RengarAppState();
}

class _RengarAppState extends State<RengarApp> {
  AppDeviceInfo? _resolvedDeviceInfo;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      if (widget.deviceInfo != null)
        deviceInfoProvider.overrideWithValue(widget.deviceInfo!)
      else if (widget._startup)
        deviceInfoProvider.overrideWith(
          (ref) =>
              _resolvedDeviceInfo ??
              AppDeviceInfo.fromNative(
                operatingSystem: Platform.operatingSystem,
                operatingSystemVersion: Platform.operatingSystemVersion,
                data: Platform.isMacOS || Platform.isWindows || Platform.isLinux
                    ? {'type': 'pc'}
                    : null,
              ),
        ),
      if (widget.controller != null)
        musicControllerOverrideProvider.overrideWithValue(widget.controller),
      if (widget.appUpdateService != null)
        appUpdateServiceProvider.overrideWithValue(widget.appUpdateService!),
    ],
    child: _RengarAppContent(
      startup: widget._startup,
      onDeviceInfoResolved: (info) => _resolvedDeviceInfo = info,
    ),
  );
}

class _RengarAppContent extends ConsumerStatefulWidget {
  const _RengarAppContent({
    required this.startup,
    required this.onDeviceInfoResolved,
  });

  final bool startup;
  final ValueChanged<AppDeviceInfo> onDeviceInfoResolved;

  @override
  ConsumerState<_RengarAppContent> createState() => _RengarAppContentState();
}

class _RengarAppContentState extends ConsumerState<_RengarAppContent>
    with WidgetsBindingObserver {
  final navigatorKey = GlobalKey<NavigatorState>();
  final desktopNavigation = DesktopNavigation();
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
  bool _bootstrapReady = false;
  bool _runtimeActivated = false;
  Object? _bootstrapError;
  bool? _initialUsageAccepted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addEarlyKeyEventHandler(_handlePlaybackKey);
    themeController.addListener(_syncWindowsCaption);
    _syncWindowsCaption();
    if (widget.startup) {
      unawaited(_runBootstrap());
    } else {
      _bootstrapReady = true;
      _activateRuntime();
      unawaited(themeController.load());
    }
  }

  @override
  void didHaveMemoryPressure() {
    if (!Platform.isIOS || !_runtimeActivated) return;
    final music = ref.read(musicControllerProvider);
    DiagnosticLog.instance.record(
      'iOS 内存警告',
      'RSS=${ProcessInfo.currentRss ~/ (1024 * 1024)} MB，队列=${music.queue.length}，'
          '播放状态=${music.player.processingState.name}，前后台=${WidgetsBinding.instance.lifecycleState?.name}',
    );
    music.clearRecommendationCache();
  }

  KeyEventResult _handlePlaybackKey(KeyEvent event) {
    if (SourceImportProgress.visible.value) return KeyEventResult.handled;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (!_bootstrapReady ||
        focus?.widget is EditableText ||
        focus?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final usesCommand =
        Platform.isMacOS ||
        (Platform.isIOS && ref.read(deviceInfoProvider).isPad);
    final command = usesCommand
        ? keyboard.isMetaPressed && !keyboard.isControlPressed
        : keyboard.isControlPressed && !keyboard.isMetaPressed;
    if (keyboard.isAltPressed || keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final toggle =
        key == LogicalKeyboardKey.space &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed;
    final previous = command && key == LogicalKeyboardKey.arrowLeft;
    final next = command && key == LogicalKeyboardKey.arrowRight;
    if (!toggle && !previous && !next) return KeyEventResult.ignored;

    final music = ref.read(musicControllerProvider);
    if (toggle ? music.current == null : !music.canSkipTracks) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      if (toggle) {
        unawaited(music.togglePlayback());
      } else if (previous) {
        unawaited(music.previousTrack());
      } else {
        unawaited(music.nextTrack());
      }
    }
    return KeyEventResult.handled;
  }

  Future<void> _runBootstrap() async {
    if (_bootstrapError != null && mounted) {
      setState(() => _bootstrapError = null);
    }
    try {
      // Pre-warm the shared WebView host in the background without blocking startup.
      PluginWebView.defaultHost.warmup();
      final results = await Future.wait<Object?>([
        AppDeviceInfo.load(),
        _initializeAudio(),
        DuoMode.load(),
        themeController.load(),
        SharedPreferences.getInstance(),
      ]);
      if (!mounted) return;
      final deviceInfo = results[0] as AppDeviceInfo;
      final prefs = results[4] as SharedPreferences;
      GlassSettings.load(prefs);
      await Portal.initialize(prefs: prefs, verifyRemote: false);
      unawaited(Portal.refreshSession(prefs: prefs));
      widget.onDeviceInfoResolved(deviceInfo);
      ref.invalidate(deviceInfoProvider);
      _initialUsageAccepted =
          prefs.getBool(UsageStatementGate.preferenceKey) ?? false;
      _activateRuntime();
      // A CarPlay-only launch may never draw the phone's usage gate.
      if (Platform.isIOS && _initialUsageAccepted == true) {
        unawaited(
          _ensureMusicReady().catchError((Object error, StackTrace stack) {
            AppErrors.report(error, stack: stack, context: '车载音乐初始化');
          }),
        );
      }
      setState(() {
        _bootstrapReady = true;
        _bootstrapError = null;
      });
    } catch (error, stack) {
      AppErrors.report(error, stack: stack, context: '应用初始化');
      if (!mounted) return;
      setState(() => _bootstrapError = error);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) notifications.showMessage(error.toString());
      });
    }
  }

  void _activateRuntime() {
    if (_runtimeActivated) return;
    _runtimeActivated = true;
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
    pluginErrors = PluginRuntime.errors.listen(notifications.showMessage);
    appErrors = AppErrors.stream.listen(notifications.showMessage);
    qualitySwitches = ref.read(musicControllerProvider).qualitySwitches.listen((
      change,
    ) {
      notifications.showMessage(
        '${change.unavailable}音质不可用，已自动切换成${change.selected}',
      );
    });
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
    FocusManager.instance.removeEarlyKeyEventHandler(_handlePlaybackKey);
    themeController.removeListener(_syncWindowsCaption);
    menuBar?.dispose();
    desktopClose?.dispose();
    desktopLyrics?.dispose();
    pluginErrors?.cancel();
    appErrors?.cancel();
    qualitySwitches?.cancel();
    notifications.dispose();
    desktopNavigation.dispose();
    themeController.dispose();
    super.dispose();
  }

  Future<void> _ensureMusicReady() => initialization ??= _initializeMusic();

  Future<void> _initializeMusic() async {
    final music = ref.read(musicControllerProvider);
    try {
      await music.initialize();
    } catch (_) {
      initialization = null;
      rethrow;
    }
    if (Platform.isIOS && mounted) {
      unawaited(CarPlayLibrary(music).connect());
    }
  }

  Widget _buildHome() {
    if (_bootstrapError != null) {
      return Scaffold(
        body: Center(
          child: RetryRefreshButton(
            tooltip: '重新启动',
            diameter: 48,
            iconSize: 24,
            target: const Size.square(54),
            onPressed: _runBootstrap,
          ),
        ),
      );
    }
    if (!_bootstrapReady) return const StartupScreen();
    return UsageStatementGate(
      initialAccepted: _initialUsageAccepted,
      onAccepted: _ensureMusicReady,
      child: MusicHome(
        themeController: themeController,
        startupInitialization: () => initialization,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final device = _bootstrapReady ? ref.watch(deviceInfoProvider) : null;
    final isDesktop = device != null && (device.isPad || device.isPc);
    final os = device?.operatingSystem ?? Platform.operatingSystem;
    final isPad = device?.isPad ?? false;
    final hasTopBar = isPad || os == "windows" || os == "macos";
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) => MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [
          // Register before the initial route is pushed, while device detection runs.
          if (!_bootstrapReady || hasTopBar) desktopNavigation,
        ],
        title: 'RengarMusic',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(themeController.color, Brightness.light),
        darkTheme: buildAppTheme(themeController.color, Brightness.dark),
        themeMode: themeController.mode,
        builder: (context, child) => DesktopLyricsScope(
          controller: desktopLyrics,
          child: BackTooltipPolicy(
            hideTooltip: isDesktop,
            child: GlobalNotifications(
              controller: notifications,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: Stack(
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: playerSheetVisible,
                      builder: (context, playerVisible, child) {
                        final data = MediaQuery.of(context);
                        final overlay =
                            !playerVisible && _bootstrapReady && hasTopBar;
                        final top = overlay
                            ? desktopTitleBarHeight +
                                  (isPad ? data.padding.top : 0)
                            : data.padding.top;
                        return MediaQuery(
                          data: data.copyWith(
                            padding: data.padding.copyWith(top: top),
                            viewPadding: data.viewPadding.copyWith(
                              top: overlay
                                  ? desktopTitleBarHeight +
                                        (isPad ? data.viewPadding.top : 0)
                                  : data.viewPadding.top,
                            ),
                          ),
                          child: child!,
                        );
                      },
                      child: Stack(
                        children: [
                          ?child,
                          GlobalNotificationView(controller: notifications),
                        ],
                      ),
                    ),
                    if (hasTopBar)
                      Positioned.fill(
                        top: isPad ? MediaQuery.paddingOf(context).top : 0,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: playerSheetVisible,
                          builder: (context, playerVisible, _) =>
                              (isPad || os == 'macos') && playerVisible
                              ? const SizedBox.shrink()
                              : DesktopTitleBar(
                                  isPad: isPad,
                                  isMacOS: os == 'macos',
                                  controlsVisible: playerWindowControlsVisible,
                                  navigation: desktopNavigation,
                                  showNavigation:
                                      !playerVisible && _bootstrapReady,
                                  glass: !playerVisible,
                                  onPointerActivity: () {
                                    if (playerSheetVisible.value) {
                                      playerWindowPointerActivity.value++;
                                    }
                                  },
                                ),
                        ),
                      ),
                    Positioned.fill(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: SourceImportProgress.visible,
                        builder: (_, busy, _) => busy
                            ? const AbsorbPointer()
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        home: DesktopNavigationScope(
          navigation: desktopNavigation,
          child: _buildHome(),
        ),
      ),
    );
  }
}
