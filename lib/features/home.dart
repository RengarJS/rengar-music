import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/portal_profile_page.dart';
import 'package:rengar_music/features/mini_player.dart' show PlayerGlassCard;
import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/features/glass_settings_page.dart';
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:rengar_music/core/mobile_pickers.dart';

import 'dart:async';

import 'package:rengar_music/core/source_files.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:rengar_music/features/desktop_lyrics_settings.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/device_layout.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/diagnostic_log_page.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/play_ranking_page.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/song_list_layout.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:rengar_music/features/about_page.dart';
import 'package:rengar_music/features/audio_cache_page.dart';
import 'package:rengar_music/features/back_to_top.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:rengar_music/features/source_import_dialogs.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

part 'home_sidebar.dart';
part 'default_layout.dart';
part 'navbar_layout.dart';

const _capabilityNames = {
  'search': '搜索',
  'discover': '发现',
  'music.resolve': '播放、下载',
  'lyrics.get': '歌词',
  'playlist.list': '歌单列表',
  'playlist.detail': '歌单详情',
  'rank.detail': '榜单详情',
  'audio.transform': '音频处理',
};

const _themeModeOptions = [
  (mode: ThemeMode.system, icon: SolarIconsOutline.devices, label: '跟随系统'),
  (mode: ThemeMode.light, icon: SolarIconsOutline.sun2, label: '浅色模式'),
  (mode: ThemeMode.dark, icon: SolarIconsOutline.moon, label: '深色模式'),
];

Widget _themeModeLabel(IconData icon, String label) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [Icon(icon, size: 20), const SizedBox(width: 8), Text(label)],
);

Offset _sidebarTooltipPosition(TooltipPositionContext context) {
  const gap = 8.0;
  final maxX = (context.overlaySize.width - context.tooltipSize.width).clamp(
    0.0,
    double.infinity,
  );
  final maxY = (context.overlaySize.height - context.tooltipSize.height).clamp(
    0.0,
    double.infinity,
  );
  return Offset(
    (context.target.dx + context.targetSize.width / 2 + gap).clamp(0.0, maxX),
    (context.target.dy - context.tooltipSize.height / 2).clamp(0.0, maxY),
  );
}

class MusicHome extends ConsumerStatefulWidget {
  const MusicHome({
    super.key,
    required this.themeController,
    this.startupInitialization,
    this.startupUpdateDelay = const Duration(seconds: 2),
  });
  final AppThemeController themeController;
  final Future<void>? Function()? startupInitialization;
  final Duration startupUpdateDelay;
  @override
  ConsumerState<MusicHome> createState() => _MusicHomeState();
}

class _MusicHomeState extends ConsumerState<MusicHome> {
  late final AppLifecycleListener _lifecycle;
  final _recommendations = GlobalKey<RecommendationsState>();
  DesktopNavigation? _titleBar;
  int tab = 0;
  bool showingSearch = false;
  bool searchMounted = false;
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  bool importingSource = false;
  late final _sourceFiles = SourceFiles(
    busy: () => importingSource,
    onFile: (bytes) => importSource(fileBytes: bytes),
    onError: message,
  );
  final desktopFocus = FocusNode();
  final search = TextEditingController();
  final _recommendationCategoryMenu = MenuController();
  final _recommendationChartMenu = MenuController();
  DesktopLyrics? _desktopLyrics;
  StreamSubscription<void>? _desktopLyricsSettingsRequests;
  bool _desktopLyricsSettingsOpen = false;
  late final _pageNavigation = ref.read(pageNavigationProvider);
  MusicController get music => ref.read(musicControllerProvider);

  @override
  void initState() {
    super.initState();
    _pageNavigation.wrap = _pageNavbar;
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(music.ensureCatalog()),
    );
    if (widget.startupInitialization != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => checkStartupUpdate());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lyrics = DesktopLyricsScope.maybeOf(context);
    if (identical(lyrics, _desktopLyrics)) return;
    _desktopLyricsSettingsRequests?.cancel();
    _desktopLyrics = lyrics;
    _desktopLyricsSettingsRequests = lyrics?.settingsRequests.listen((_) {
      if (mounted) openDesktopLyricsSettings(lyrics);
    });
  }

  Future<void> checkStartupUpdate() async {
    try {
      await widget.startupInitialization?.call();
      if (!mounted) return;
      await _sourceFiles.start();
      if (!mounted) return;
      if (widget.startupUpdateDelay > Duration.zero) {
        await Future<void>.delayed(widget.startupUpdateDelay);
        if (!mounted) return;
      }
      final source = music.selectedSource;
      if (source != null) await updateSource(source, automatic: true);
    } catch (_) {
      // Startup and update checks must not interrupt normal app use.
    }
    if (!mounted) return;
    await _checkAppUpdateOnStartup();
  }

  Future<void> _checkAppUpdateOnStartup() async {
    try {
      final service = ref.read(appUpdateServiceProvider);
      final result = await service.checkForUpdate(
        requireKnownCurrentVersion: true,
      );
      if (!mounted || !result.hasUpdate) return;
      await showAppUpdateDialog(
        context,
        service: service,
        checkResult: result,
        onMessage: message,
      );
    } catch (_) {
      // Silent startup check must never disturb normal app use.
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (_pageNavigation.wrap == _pageNavbar) _pageNavigation.wrap = null;
    _titleBar?.discoverySearch = null;
    _desktopLyricsSettingsRequests?.cancel();
    _sourceFiles.dispose();
    desktopFocus.dispose();
    search.dispose();
    super.dispose();
  }

  void message(String text) {
    if (mounted) {
      GlobalNotifications.of(context).showMessage(text);
    }
  }

  Future<bool> confirmSource(
    PluginManifest manifest, {
    String? action,
    String? currentVersion,
  }) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => GlassAlertDialog(
            title: Text(action == '更新' ? '发现插件更新' : '外部插件安全提示'),
            content: SingleChildScrollView(
              child: Text(
                '${action == null ? '' : '当前版本：${currentVersion?.isNotEmpty == true ? currentVersion : '未知'}\n新版本：${manifest.version.isNotEmpty ? manifest.version : '未知'}\n\n'}${manifest.name}（${manifest.id}）\n类型：${manifest.isAdapter ? '协议适配器' : pluginType(manifest.providers)}${action == null ? ' · ${manifest.version}' : ''}\n\n此插件会运行 JavaScript，可使用搜索词和资源编号发起网络请求。请只安装信任的插件。',
              ),
            ),
            actions: [
              GlassButton.ghost(
                onPressed: () => Navigator.pop(ctx, false),
                label: const Text('取消'),
              ),
              GlassButton.primary(
                onPressed: () => Navigator.pop(ctx, true),
                label: Text(action ?? '继续导入'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> chooseSourceImport() async {
    if (importingSource) return;
    final remote = await showDialog<bool>(
      context: context,
      builder: (ctx) => const SourceImportChoiceDialog(),
    );
    if (!mounted || remote == null) return;
    if (!remote) {
      await importSource();
      return;
    }
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => const RemoteSourceImportDialog(),
    );
    if (url != null && mounted) await importSource(url: url);
  }

  Future<void> importSource({String? url, List<int>? fileBytes}) async {
    if (importingSource) return;
    importingSource = true;
    final progress = SourceImportProgress();
    void showProgress() {
      if (mounted) progress.show(context);
    }

    try {
      String? importedId;
      final result = await music.importSource(
        fileBytes: fileBytes,
        onProcessing: showProgress,
        chooseAdapter: (choices) async {
          progress.hide();
          if (!mounted) return null;
          return showDialog<MusicSource>(
            context: context,
            builder: (_) => AdapterChoiceDialog(adapters: choices),
          );
        },
        url: url,
        confirm: (manifest, existing) async {
          progress.hide();
          importedId = manifest.id;
          final accepted = await confirmSource(
            manifest,
            action: existing == null ? null : '替换',
            currentVersion: existing?.version,
          );
          if (accepted && mounted) showProgress();
          return accepted && mounted;
        },
      );
      if (result == SourceImportResult.imported) {
        final added = music.sources
            .where((s) => s.pluginId == importedId)
            .firstOrNull;
        final error = added == null ? null : music.activationError(added);
        message(error == null ? '插件已导入' : '插件已导入，未启用：$error');
      }
      if (result == SourceImportResult.replaced) message('插件已替换');
      if (result == SourceImportResult.sameVersion) message('该版本插件已导入');
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message(url == null ? '导入失败，请选择有效的插件文件' : '导入失败，请检查插件地址后重试');
    } finally {
      progress.hide();
      importingSource = false;
      _sourceFiles.resume();
    }
  }

  Future<void> updateSource(
    MusicSource source, {
    bool automatic = false,
  }) async {
    if (importingSource) return;
    importingSource = true;
    final notifications = GlobalNotifications.of(context);
    var showingProgress = !automatic;
    var acceptedUpdate = false;
    if (!automatic) notifications.showProgress('正在检查插件更新…');
    try {
      final result = await music.updateSource(
        source,
        confirm: (manifest) async {
          if (!mounted ||
              (automatic && music.selectedSource?.id != source.id)) {
            return false;
          }
          if (!automatic) notifications.clearProgress();
          final confirmed = await confirmSource(
            manifest,
            action: '更新',
            currentVersion: source.version,
          );
          if (confirmed &&
              mounted &&
              (!automatic || music.selectedSource?.id == source.id)) {
            notifications.showProgress('正在更新插件…');
            showingProgress = true;
            acceptedUpdate = true;
            return true;
          }
          return false;
        },
      );
      if (result == SourceUpdateResult.updated) message('插件已更新');
      if (!automatic && result == SourceUpdateResult.upToDate) {
        message('未发现可用更新');
      }
    } on PluginException {
      // Plugin errors are shown by the global notification listener.
    } on FormatException catch (error) {
      if (!automatic || acceptedUpdate) message(error.message);
    } catch (_) {
      if (!automatic || acceptedUpdate) message('更新失败，请检查网络后重试');
    } finally {
      if (mounted && showingProgress) {
        notifications.clearProgress();
      }
      importingSource = false;
      _sourceFiles.resume();
    }
  }

  Future<void> showCapabilities(MusicSource source) => showDialog<void>(
    context: context,
    builder: (ctx) => GlassAlertDialog(
      title: Text(source.name),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (music.activationError(source) case final error?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '无法启用：$error',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
            ),
          for (final (index, p) in [
            ?source.aggregate,
            ...source.platforms,
          ].indexed) ...[
            if (index > 0) const Divider(height: 0.5, thickness: 0.5),
            AppListRow(
              padding: const EdgeInsets.symmetric(vertical: 10),
              minHeight: 44,
              title: Text(p.name),
              subtitle: Text(
                [
                  for (final c in p.capabilities)
                    if (c == 'search')
                      '搜索（${p.searchTypes.map((t) => t.name).join('、')}）'
                    else
                      _capabilityNames[c] ?? c,
                ].join('、'),
              ),
            ),
          ],
        ],
      ),
      actions: [
        GlassButton.secondary(
          onPressed: () => Navigator.pop(ctx),
          label: const Text('关闭'),
        ),
      ],
    ),
  );

  Future<void> togglePlugin(MusicSource source, bool enabled) async {
    try {
      await music.enableSource(source, enabled);
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message('切换插件状态失败，请检查本地存储后重试');
    }
  }

  Future<void> showSourceMenu(
    MusicSource source,
    Offset? position, {
    BuildContext? buttonContext,
    bool haptic = true,
  }) async {
    final platforms = source.platforms
        .where((p) => music.qualityForPlatform(source, p) != null)
        .toList();
    if (haptic) HapticFeedback.mediumImpact();
    final action = await showBubbleMenu<String>(
      context: buttonContext ?? context,
      width: 224,
      globalPosition: position,
      items: [
        if (platforms.isNotEmpty)
          const PopupMenuItem(
            value: 'quality',
            child: Row(
              children: [
                Icon(SolarIconsOutline.tuning_2, size: 20),
                SizedBox(width: 12),
                Text('音质管理'),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'update',
          child: Row(
            children: [
              Icon(SolarIconsOutline.cloudDownload, size: 20),
              SizedBox(width: 12),
              Text('更新插件'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(SolarIconsOutline.trashBinMinimalistic, size: 20),
              SizedBox(width: 12),
              Text('删除插件'),
            ],
          ),
        ),
      ],
    );
    if (!mounted) return;
    if (!music.sources.contains(source)) return;
    if (action == 'quality') return showQualities(source, platforms);
    if (action == 'update') {
      await updateSource(source);
      return;
    }
    if (action != 'delete') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassAlertDialog(
        title: const Text('删除插件？'),
        content: Text('将从本机移除「${source.name}」。'),
        actions: [
          GlassButton.ghost(
            onPressed: () => Navigator.pop(ctx, false),
            label: const Text('取消'),
          ),
          GlassButton.destructive(
            onPressed: () => Navigator.pop(ctx, true),
            label: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await music.removeSource(source);
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message('删除插件失败，请检查本地存储后重试');
    }
  }

  void _visitHome(int nextTab, bool nextSearch) {
    if (tab == nextTab && showingSearch == nextSearch) return;
    final previousTab = tab;
    final previousSearch = showingSearch;
    void restore(int index, bool searchVisible) {
      if (!mounted) return;
      if (!searchVisible) FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        tab = index;
        showingSearch = searchVisible;
        searchMounted |= searchVisible;
      });
    }

    DesktopNavigationScope.maybeOf(context)?.visitHome(
      () => restore(previousTab, previousSearch),
      () => restore(nextTab, nextSearch),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(musicControllerProvider);
    final device = ref.watch(deviceInfoProvider);
    final wideHome = device.isPad || device.isPc;
    final inset = wideHome ? MediaQuery.paddingOf(context).top : 0.0;
    if (device.isPad ||
        (device.isPc &&
            (device.operatingSystem == 'macos' ||
                device.operatingSystem == 'windows'))) {
      _titleBar = DesktopNavigationScope.maybeOf(context);
      _titleBar?.discoverySearch = searchEntry(
        compact: true,
        discovery: !showingSearch,
        showAppLogo: music.browsingSource == null,
        onPlatformSelected: (id) {
          if (!showingSearch) {
            _recommendations.currentState?.selectProvider(id);
          } else if (id != music.selectedProvider) {
            final query = music.hasSearched ? music.searchQuery : null;
            music.selectProvider(id);
            if (query != null) music.search(query);
          }
        },
      );
    }
    return PageScaffoldMessenger(
      messengerKey: _messengerKey,
      child: Builder(
        builder: (context) {
          void selectTab(int value) {
            _visitHome(value, false);
            if (value != tab) {
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).removeCurrentSnackBar();
            }
            if (showingSearch) {
              FocusManager.instance.primaryFocus?.unfocus();
            }
            setState(() {
              tab = value;
              showingSearch = false;
            });
          }

          final pages = IndexedStack(
            index: tab,
            children: [
              BackToTop(child: recommendPage(wideHome, inset)),
              BackToTop(child: playlistPage(wideHome, inset)),
              BackToTop(child: profilePage(wideHome, inset)),
            ],
          );
          final showPlayer =
              music.current != null || music.resolvingSong != null;
          return PopScope(
            canPop: !wideHome || !showingSearch,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop && showingSearch) closeSearch();
            },
            child: NavbarLayout(
              tab: tab,
              selectTab: selectTab,
              extendBody: true,
              themeController: widget.themeController,
              onSettings: () => openPage("设置", settingsPage, showPlayer: false),
              onProfile: openProfile,
              child: wideHome
                  ? FloatingPlayer(
                      music: music,
                      visible: showPlayer,
                      wideLayout: true,
                      child: SafeArea(
                        top: false,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Offstage(
                              offstage: showingSearch,
                              child: ExcludeFocus(
                                excluding: showingSearch,
                                child: TickerMode(
                                  enabled: !showingSearch,
                                  child: pages,
                                ),
                              ),
                            ),
                            if (searchMounted)
                              Offstage(
                                offstage: !showingSearch,
                                child: ExcludeFocus(
                                  excluding: !showingSearch,
                                  child: TickerMode(
                                    enabled: showingSearch,
                                    child: BackToTop(
                                      child: SafeArea(
                                        child: MusicSearchPage(
                                          music: music,
                                          controller: search,
                                          showSearchBar: _titleBar == null,
                                          onCancel: closeSearch,
                                          wideLayout: true,
                                          active: showingSearch,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    )
                  : FloatingPlayer(
                      music: music,
                      visible: showPlayer,
                      wideLayout: false,
                      overNavigation: true,
                      child: SafeArea(bottom: false, child: pages),
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _pageNavbar(
    BuildContext routeContext,
    Widget page, {
    bool splitSettings = false,
    int? selectedTab,
  }) {
    void returnHome() {
      final home = ModalRoute.of(context);
      if (home != null) {
        Navigator.of(routeContext).popUntil((route) => route == home);
      }
    }

    return NavbarLayout(
      tab: selectedTab ?? tab,
      themeController: widget.themeController,
      selectTab: (index) {
        returnHome();
        _visitHome(index, false);
        FocusManager.instance.primaryFocus?.unfocus();
        setState(() {
          tab = index;
          showingSearch = false;
        });
      },
      onProfile: openProfile,
      onSettings: () {
        if (!splitSettings) {
          openPage("设置", settingsPage, showPlayer: false);
        }
      },
      child: page,
    );
  }

  void openProfile() => openPage(
    '设置',
    () => settingsPage(openProfileSection: true),
    showPlayer: false,
  );

  /// [layout] accepts default, navbar, a bool or per-device [DeviceLayout] values.
  Future<void> openPage(
    String title,
    Widget Function() content, {
    Object layout = true,
    int? selectedTab,
    bool showAppBar = true,
    bool slideUp = false,
    bool showPlayer = true,
    bool immersiveHeader = false,
  }) async {
    Widget buildPage(BuildContext routeContext) => Consumer(
      builder: (routeContext, ref, _) {
        final music = ref.watch(musicControllerProvider);
        final device = ref.watch(deviceInfoProvider);
        final wideLayout = device.isPad || device.isPc;
        final body = content();
        final splitSettings = body is _SplitSettings;
        final page = MusicPageScaffold(
          music: music,
          showPlayer: showPlayer,
          wideLayout: wideLayout,
          appBar: showAppBar ? musicAppBar(routeContext, title: title) : null,
          body: SafeArea(top: !immersiveHeader && !splitSettings, child: body),
        );
        return switch (DeviceLayout.resolve(layout, device.type)) {
          PageLayout.none => page,
          PageLayout.standard => DefaultLayout(child: page),
          PageLayout.navbar => _pageNavbar(
            routeContext,
            page,
            splitSettings: splitSettings,
            selectedTab: selectedTab,
          ),
        };
      },
    );

    await Navigator.of(context).push(
      slideUp
          ? PageRouteBuilder<void>(
              pageBuilder: (context, animation, secondaryAnimation) =>
                  buildPage(context),
              transitionDuration: const Duration(milliseconds: 300),
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (
                context,
                animation,
                secondaryAnimation,
                child,
              ) => child,
            )
          : MaterialPageRoute<void>(builder: buildPage),
    );
  }

  Future<void> openDesktopLyricsSettings(DesktopLyrics lyrics) async {
    if (_desktopLyricsSettingsOpen) return;
    _desktopLyricsSettingsOpen = true;
    try {
      await openPage('桌面歌词设置', () => lyricsSettings(lyrics), showPlayer: false);
    } finally {
      _desktopLyricsSettingsOpen = false;
    }
  }

  void _submitDesktopSearch(String value) {
    desktopFocus.unfocus();
    openSearch(query: value.trim());
  }

  bool _openingSearch = false;

  Future<void> openSearch({String? query}) async {
    if (_openingSearch) return;
    if (_recommendationCategoryMenu.isOpen) _recommendationCategoryMenu.close();
    if (_recommendationChartMenu.isOpen) _recommendationChartMenu.close();
    if (!music.canSearchCurrentPlatform && music.needsCatalog) {
      _openingSearch = true;
      try {
        await music.ensureCatalog();
      } finally {
        _openingSearch = false;
      }
      if (!mounted) return;
    }
    if (!music.canSearchCurrentPlatform) {
      message('当前暂无可用的搜索平台');
      return;
    }
    final device = ref.read(deviceInfoProvider);
    if (device.isPad || device.isPc) {
      if (query != null) {
        _titleBar?.navigator?.popUntil((route) => route.isFirst);
      }
      _visitHome(tab, true);
      setState(() {
        searchMounted = true;
        showingSearch = true;
      });
      if (query != null && query.isEmpty) {
        search.clear();
        music.clearSearch();
      } else if (query != null) {
        music.addSearchHistory(query);
        music.search(query);
      }
    } else {
      openPage(
        '搜索音乐',
        searchPage,
        layout: const DeviceLayout(mobile: false),
        showAppBar: false,
        slideUp: true,
      );
    }
  }

  void closeSearch() {
    _visitHome(tab, false);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => showingSearch = false);
  }

  Widget searchEntry({
    bool showAppLogo = false,
    bool discovery = false,
    bool compact = false,
    ValueChanged<String>? onPlatformSelected,
  }) => MusicSearchBar(
    compact: compact,
    controller: compact ? search : null,
    focusNode: compact ? desktopFocus : null,
    onSubmitted: compact ? _submitDesktopSearch : null,
    history: compact ? music.searchHistory : null,
    onHistoryFocus: compact ? music.loadSearchHistory : null,
    onHistoryRemove: compact ? music.removeSearchHistory : null,
    onHistoryClear: compact ? music.clearSearchHistory : null,
    providers: [
      ...music.searchProviders,
      if (discovery)
        ...music.recommendationProviders.where((p) => !p.canSearch),
    ],
    selectedProvider: music.selectedProvider,
    onPlatformSelected: onPlatformSelected ?? music.selectProvider,
    onTap: openSearch,
    showAppLogo: showAppLogo,
    hintText: showAppLogo
        ? '音乐，让每一刻更动听'
        : music.canSearchCurrentPlatform
        ? '搜索歌曲或歌手'
        : '搜索平台暂不可用',
  );

  Widget recommendPage(bool sideNavigation, double inset) => Recommendations(
    key: _recommendations,
    topInset: inset,
    music: music,
    leftPadding: sideNavigation ? 16 : 24,
    wideLayout: sideNavigation,
    searchActive: showingSearch,
    onManagePlugins: () => openPage('插件管理', sourcePage, showPlayer: false),
    categoryMenu: _recommendationCategoryMenu,
    chartMenu: _recommendationChartMenu,
    searchBarBuilder: _titleBar != null
        ? null
        : (onPlatformSelected) => searchEntry(
            showAppLogo: music.browsingSource == null,
            discovery: true,
            onPlatformSelected: onPlatformSelected,
          ),
  );

  Widget playlistPage(bool sideNavigation, double inset) => LayoutBuilder(
    builder: (context, constraints) => CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            sideNavigation ? 16 : 24,
            16 + inset,
            24,
            32,
          ),
          sliver: SliverList.list(
            children: [
              if (!sideNavigation) ...[
                searchEntry(),
                const SizedBox(height: 30),
              ],
              LocalPlaylists(music: music, wideLayout: sideNavigation),
            ],
          ),
        ),
        const PlayerScrollEnd(),
      ],
    ),
  );

  Widget profilePage(
    bool sideNavigation,
    double inset,
  ) => ValueListenableBuilder(
    valueListenable: Portal.session,
    builder: (context, session, _) => CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            sideNavigation ? 16 : 24,
            16 + inset,
            24,
            32,
          ),
          sliver: SliverList.list(
            children: [
              if (!sideNavigation) ...[
                Row(
                  children: [
                    Expanded(child: searchEntry()),
                    const SizedBox(width: 8),
                    InsetGlassIconButton(
                      tooltip: '外观与主题色',
                      onPressed: () => showMobileThemeSheet(
                        context: context,
                        themeController: widget.themeController,
                      ),
                      diameter: 44,
                      target: const Size.square(50),
                      icon: const Icon(SolarIconsOutline.palette2, size: 23),
                    ),
                    const SizedBox(width: 4),
                    InsetGlassIconButton(
                      tooltip: '设置',
                      onPressed: () =>
                          openPage('设置', settingsPage, showPlayer: false),
                      diameter: 44,
                      target: const Size.square(50),
                      icon: const Icon(SolarIconsOutline.settings, size: 23),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
              ],
              const PortalAccountCard(),
              const SizedBox(height: 28),
              if (session != null) ...[
                Text(
                  '音乐记录',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
              ],
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = sideNavigation && constraints.maxWidth >= 900
                      ? 3
                      : sideNavigation && constraints.maxWidth >= 540
                      ? 2
                      : 1;
                  final width =
                      (constraints.maxWidth - 12 * (columns - 1)) / columns;
                  final entries =
                      <
                        ({
                          IconData icon,
                          Color color,
                          String title,
                          String subtitle,
                          VoidCallback onTap,
                        })
                      >[
                        if (session != null) ...[
                          (
                            icon: SolarIconsOutline.history,
                            color: const Color(0xff5b7fa6),
                            title: '最近播放',
                            subtitle: '找回最近听过的歌曲',
                            onTap: () {
                              music.loadRecentPlays(force: true);
                              openPage(
                                '最近播放',
                                recentPlaysPage,
                                layout: const DeviceLayout(
                                  pc: PageLayout.navbar,
                                ),
                                selectedTab: profileTab,
                                showAppBar: false,
                                immersiveHeader: true,
                              );
                            },
                          ),
                          (
                            icon: SolarIconsOutline.ranking,
                            color: const Color(0xffb88746),
                            title: '听歌排行',
                            subtitle: '查看常听的歌曲',
                            onTap: () {
                              music.loadPlayCounts(force: true);
                              openPage(
                                '听歌排行',
                                () => PlayRankingPage(
                                  music: music,
                                  wideLayout: sideNavigation,
                                ),
                                layout: const DeviceLayout(
                                  pc: PageLayout.navbar,
                                ),
                                selectedTab: profileTab,
                                showAppBar: false,
                                immersiveHeader: true,
                              );
                            },
                          ),
                        ],
                        (
                          icon: SolarIconsOutline.downloadMinimalistic,
                          color: const Color(0xff4a8f7b),
                          title: '下载管理',
                          subtitle: '查看和管理下载',
                          onTap: () {
                            music.downloads.load();
                            openPage(
                              '下载管理',
                              () => DownloadsView(music: music),
                              layout: const DeviceLayout(pc: PageLayout.navbar),
                              selectedTab: profileTab,
                            );
                          },
                        ),
                      ];

                  Widget entryBadge(IconData icon, Color color) =>
                      SettingsIconBadge(
                        icon: icon,
                        color: color,
                        size: 42,
                        iconSize: 20,
                        radius: 12,
                      );

                  if (columns == 1) {
                    return AppSection(
                      dividerIndent: 70,
                      children: [
                        for (final entry in entries)
                          AppListRow(
                            leading: entryBadge(entry.icon, entry.color),
                            title: Text(entry.title),
                            subtitle: Text(entry.subtitle),
                            showChevron: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            minHeight: 64,
                            onTap: entry.onTap,
                          ),
                      ],
                    );
                  }

                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final entry in entries)
                        SizedBox(
                          width: width,
                          child: AppEntryCard(
                            leading: entryBadge(entry.icon, entry.color),
                            title: entry.title,
                            subtitle: entry.subtitle,
                            onTap: entry.onTap,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const PlayerScrollEnd(),
      ],
    ),
  );

  Widget recentPlaysPage() {
    final loggedIn = Portal.isLoggedIn;
    final songs = music.recentPlays;
    final device = ref.read(deviceInfoProvider);
    Widget songTile(Song song) => QueueSongTile(
      music: music,
      song: song,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SizedBox(
          width: 52,
          height: 52,
          child: Artwork(url: song.cover, radius: 9),
        ),
        minTileHeight: 72,
        title: SongDetails(song: song, showAlbum: true),
      ),
    );
    return CustomScrollView(
      slivers: [
        const GlassSliverAppBar(title: '最近播放'),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          sliver: SliverList.list(
            children: [
              if (!loggedIn)
                const PortalLoginPrompt(
                  icon: SolarIconsOutline.history,
                  title: '登录后查看最近播放',
                  subtitle: '播放记录会自动同步到云端，跨设备随时续听。',
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '歌曲  ${songs.length}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (songs.isNotEmpty) ...[
                      GlassButton.ghost(
                        compact: true,
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => GlassAlertDialog(
                              title: const Text('清空最近播放？'),
                              content: const Text('将清空云端最近播放记录，不会影响听歌排行。'),
                              actions: [
                                GlassButton.ghost(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  label: const Text('取消'),
                                ),
                                GlassButton.destructive(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  label: const Text('清空'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed != true || !mounted) return;
                          try {
                            await music.clearRecentPlays();
                          } catch (_) {
                            message('清空最近播放失败，请重试');
                          }
                        },
                        label: const Text('清空'),
                      ),
                      const SizedBox(width: 6),
                    ],
                    GlassPlayAllButton(
                      onPressed: songs.isEmpty
                          ? null
                          : () => music.play(songs.first, songs: songs),
                    ),
                  ],
                ),
                if (songs.isEmpty)
                  const EmptyStateView(
                    icon: SolarIconsOutline.history,
                    title: '还没有播放记录',
                    subtitle: '听过的歌曲会自动记录在这里',
                  )
                else if (device.isPad || device.isPc)
                  SongListLayout(children: songs.map(songTile).toList())
                else
                  ...songs.map(songTile),
              ],
            ],
          ),
        ),
        const PlayerScrollEnd(),
      ],
    );
  }

  Widget searchPage() =>
      MusicSearchPage(music: music, controller: search, animateEntry: true);
  Widget sourcePage() {
    final device = ref.read(deviceInfoProvider);
    final wide = device.isPad || device.isPc;
    final silk = context.silk;
    final importButton = GlassButton.primary(
      expanded: !wide,
      onPressed: chooseSourceImport,
      icon: const Icon(SolarIconsOutline.addCircle, size: 18),
      label: const Text('导入插件'),
    );
    return ListView(
      padding: wide
          ? const EdgeInsets.fromLTRB(4, 0, 4, 28)
          : const EdgeInsets.fromLTRB(16, 12, 16, 36),
      children: [
        if (wide)
          Align(alignment: Alignment.centerLeft, child: importButton)
        else
          importButton,
        const SizedBox(height: 18),
        if (music.sources.isEmpty)
          const EmptyStateView(
            icon: SolarIconsOutline.widgetAdd,
            title: '还没有播放插件',
            subtitle: '导入完整插件或播放插件即可播放音乐',
            framed: true,
          ),
        ...music.sources.map((source) {
          final adapter = source.adapterId == null
              ? null
              : music.sources
                    .where((s) => s.isAdapter && s.pluginId == source.adapterId)
                    .firstOrNull;
          final scheme = Theme.of(context).colorScheme;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GestureDetector(
              onSecondaryTapDown: (details) =>
                  showSourceMenu(source, details.globalPosition, haptic: false),
              onLongPressStart: (details) =>
                  showSourceMenu(source, details.globalPosition),
              child: GlassCard(
                radius: 18,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  source.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        color: silk.label,
                                      ),
                                ),
                                if (source.version.isNotEmpty)
                                  Container(
                                    constraints: const BoxConstraints(
                                      maxWidth: 96,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: silk.fill2,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      source.version,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: silk.label2,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Builder(
                            builder: (buttonContext) => IconButton(
                              tooltip: '插件操作',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(
                                SolarIconsOutline.menuDots,
                                size: 20,
                              ),
                              onPressed: () => showSourceMenu(
                                source,
                                null,
                                buttonContext: buttonContext,
                                haptic: false,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (source.adapterId != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            adapter == null
                                ? '适配器：${source.adapterId}（未安装）'
                                : '适配器：${adapter.name}（${adapter.pluginId}）',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  fontSize: 12.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      const SizedBox(height: 13),
                      const Divider(height: 0.5, thickness: 0.5),
                      const SizedBox(height: 11),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (source.isAdapter)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: silk.fill2,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '协议适配器',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: silk.label2,
                                    ),
                              ),
                            )
                          else
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: silk.accentSoft,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: silk.chipActiveBorder,
                                  width: 0.8,
                                ),
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  splashFactory: NoSplash.splashFactory,
                                  hoverColor: silk.accentSoftHover,
                                  onTap: () => showCapabilities(source),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      pluginType(source.platforms),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: silk.accentText,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              source.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    fontSize: 12.5,
                                    color: silk.label2,
                                  ),
                            ),
                          ),
                          if (!source.isAdapter)
                            Semantics(
                              label: source.name,
                              child: AppSwitch(
                                key: ValueKey('plugin-switch-${source.id}'),
                                value: music.pluginEnabled(source),
                                onChanged: (value) =>
                                    togglePlugin(source, value),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Future<void> showQualities(
    MusicSource source,
    List<PluginProvider> platforms,
  ) => showDialog<void>(
    context: context,
    builder: (ctx) => GlassAlertDialog(
      title: const Text('音质管理'),
      scrollable: true,
      content: ListenableBuilder(
        listenable: music,
        builder: (context, _) {
          final scheme = Theme.of(context).colorScheme;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, provider) in platforms.indexed) ...[
                if (index > 0) const Divider(height: 0.5, thickness: 0.5),
                AppListRow(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minHeight: 46,
                  title: Text(
                    provider.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: AppGlass.inset(
                    child: BubbleMenuButton<String>(
                      tooltip: '选择${provider.name}音质',
                      mobilePickerTitle: '${provider.name} 音质',
                      initialValue: music.qualityForPlatform(source, provider),
                      onSelected: (value) =>
                          music.selectPlatformQuality(source, provider, value),
                      itemBuilder: (_) => [
                        for (final value in provider.qualities)
                          PopupMenuItem(
                            value: value,
                            child: Text(provider.qualityNames[value]!),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 100),
                              child: Text(
                                provider.qualityNames[music.qualityForPlatform(
                                  source,
                                  provider,
                                )]!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              SolarIconsOutline.altArrowDown,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
      actions: [
        GlassButton.primary(
          onPressed: () => Navigator.pop(ctx),
          label: const Text('完成'),
        ),
      ],
    ),
  );

  Widget lyricsSettings(DesktopLyrics lyrics) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 28),
    child: DesktopLyricsSettings(lyrics: lyrics),
  );

  Widget playbackSettings() => ValueListenableBuilder(
    valueListenable: DuoMode.buttons,
    builder: (context, buttons, _) {
      final device = ref.read(deviceInfoProvider);
      final wide = device.isPad || device.isPc;
      Future<void> save(PlayerButtons value) async {
        try {
          await DuoMode.saveButtons(value);
        } catch (_) {
          if (context.mounted) {
            GlobalNotifications.of(context).showMessage('保存播放按钮设置失败，请重试');
          }
        }
      }

      return ListView(
        padding: wide
            ? const EdgeInsets.fromLTRB(4, 0, 4, 28)
            : const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          AppSection(
            children: [
              ValueListenableBuilder(
                valueListenable: DuoMode.style,
                builder: (context, style, _) => BubbleDropdownRow<PlayerStyle>(
                  title: const Text('播放页样式'),
                  pickerTitle: '播放页样式',
                  value: style,
                  items: [
                    for (final option in PlayerStyle.values)
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) async {
                    if (value == style) return;
                    try {
                      await DuoMode.save(value);
                    } catch (_) {
                      if (context.mounted) {
                        GlobalNotifications.of(context)
                            .showMessage('保存播放页样式失败，请重试');
                      }
                    }
                  },
                ),
              ),
              AppSwitchRow(
                title: const Text('自动隐藏按钮'),
                value: buttons.enabled,
                onChanged: (enabled) =>
                    save((enabled: enabled, seconds: buttons.seconds)),
              ),
              if (buttons.enabled)
                BubbleDropdownRow<int>(
                  title: const Text('无操作后隐藏'),
                  pickerTitle: '无操作后隐藏',
                  value: buttons.seconds,
                  items: [
                    for (final seconds in DuoMode.delays)
                      DropdownMenuItem(
                        value: seconds,
                        child: Text(
                          '$seconds 秒',
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                  onChanged: (seconds) =>
                      save((enabled: true, seconds: seconds)),
                ),
            ],
          ),
        ],
      );
    },
  );

  Widget settingsPage({bool openProfileSection = false}) {
    final device = ref.read(deviceInfoProvider);
    final lyrics = DesktopLyricsScope.maybeOf(context);
    final profileSection = (
      title: '个人中心',
      icon: SolarIconsBold.userRounded,
      color: const Color(0xff8470b8),
      page: () => const PortalProfilePage(),
    );
    final playbackSection = (
      title: '播放管理',
      icon: SolarIconsBold.musicNoteSlider,
      color: const Color(0xff4a88c7),
      page: playbackSettings,
    );
    final glassSection = (
      title: '磨砂质感',
      icon: SolarIconsBold.layers,
      color: const Color(0xff3f9bb3),
      page: () => const GlassSettingsPage(),
    );
    final lyricsSection = lyrics == null
        ? null
        : (
            title: '桌面歌词设置',
            icon: SolarIconsBold.subtitles,
            color: const Color(0xff8e6bbf),
            page: () => lyricsSettings(lyrics),
          );
    final sourceSection = (
      title: '插件管理',
      icon: SolarIconsBold.widgetAdd,
      color: const Color(0xff4a80c4),
      page: sourcePage,
    );
    final logSection = (
      title: '错误日志',
      icon: SolarIconsBold.dangerCircle,
      color: const Color(0xffc98746),
      page: () => const DiagnosticLogPage(),
    );
    final cacheSection = (
      title: '音乐缓存管理',
      icon: SolarIconsBold.broom,
      color: const Color(0xffcc676a),
      page: () => AudioCachePage(cache: music.audioCache),
    );
    final aboutSection = (
      title: '关于 RengarMusic',
      icon: SolarIconsBold.infoCircle,
      color: const Color(0xff5a7ec2),
      page: aboutPage,
    );

    final sections = <_SettingsSection>[
      profileSection,
      playbackSection,
      glassSection,
      ?lyricsSection,
      sourceSection,
      logSection,
      cacheSection,
      aboutSection,
    ];
    if (device.isPad || device.isPc) {
      final splitSections = <_SettingsSection>[
        (
          title: '通用',
          icon: SolarIconsBold.settings,
          color: const Color(0xff787e8c),
          page: generalSettings,
        ),
        ...sections,
      ];
      return _SplitSettings(
        splitSections,
        isPad: device.isPad,
        initialIndex: openProfileSection
            ? splitSections.indexOf(profileSection)
            : 0,
      );
    }

    Widget sectionRow(
      _SettingsSection section, {
      Widget? subtitle,
      Widget? trailing,
    }) => AppListRow(
      leading: SettingsIconBadge(icon: section.icon, color: section.color),
      title: Text(section.title),
      subtitle: subtitle,
      trailing: trailing,
      showChevron: true,
      onTap: () => openPage(
        section.page == aboutPage ? '关于' : section.title,
        () => _SettingsContent(title: section.title, child: section.page()),
        showPlayer: false,
      ),
    );

    Widget mutedValue(String text) => Builder(
      builder: (context) => Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: context.silk.label2,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );

    return _SettingsContent(
      title: '设置',
      child: generalSettings(
        extraAppearanceRows: [
          ValueListenableBuilder<GlassSettings>(
            valueListenable: GlassSettings.current,
            builder: (context, glass, _) => sectionRow(
              glassSection,
              trailing: mutedValue(
                glass.enabled ? '${glass.intensity}%' : '已关闭',
              ),
            ),
          ),
        ],
        extraPlaybackRows: [
          ValueListenableBuilder<PlayerStyle>(
            valueListenable: DuoMode.style,
            builder: (context, style, _) =>
                sectionRow(playbackSection, trailing: mutedValue(style.label)),
          ),
        ],
        tailSections: [
          const SizedBox(height: 22),
          AppSection(
            title: '账号与音源',
            children: [
              ValueListenableBuilder(
                valueListenable: Portal.session,
                builder: (context, session, _) => sectionRow(
                  profileSection,
                  subtitle: Text(
                    session == null
                        ? '未登录'
                        : (session.nickname.isEmpty
                              ? session.email
                              : session.nickname),
                  ),
                ),
              ),
              sectionRow(
                sourceSection,
                subtitle: Text('${music.sources.length} 个已安装插件'),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSection(
            title: '数据与诊断',
            children: [sectionRow(cacheSection), sectionRow(logSection)],
          ),
          const SizedBox(height: 22),
          AppSection(children: [sectionRow(aboutSection)]),
        ],
      ),
    );
  }

  Widget generalSettings({
    List<Widget> extraAppearanceRows = const [],
    List<Widget> extraPlaybackRows = const [],
    List<Widget> tailSections = const [],
  }) => ListenableBuilder(
    listenable: widget.themeController,
    builder: (context, _) {
      final device = ref.read(deviceInfoProvider);
      final wide = device.isPad || device.isPc;
      final showAudioMixing = [
        'ios',
        'android',
      ].contains(device.operatingSystem);

      Widget icon(IconData data, Color color) =>
          SettingsIconBadge(icon: data, color: color);

      final savedMode = widget.themeController.mode;
      final savedModeLabel = _themeModeOptions
          .firstWhere(
            (o) => o.mode == savedMode,
            orElse: () => _themeModeOptions.first,
          )
          .label;
      final savedColor = widget.themeController.color;
      final silk = context.silk;

      return ListView(
        padding: wide
            ? const EdgeInsets.fromLTRB(4, 0, 4, 28)
            : const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          AppSection(
            title: '外观与显示',
            children: [
              BubbleDropdownRow<ThemeMode>(
                dropdownKey: const ValueKey('theme_mode_dropdown'),
                leading: icon(SolarIconsBold.moon, const Color(0xff6b6cb8)),
                title: const Text('外观'),
                pickerTitle: '外观模式',
                value: savedMode,
                selectedChild: Text(savedModeLabel),
                trailingIcon: SolarIconsOutline.altArrowRight,
                onPreview: widget.themeController.selectMode,
                onCancel: () => widget.themeController.selectMode(savedMode),
                items: [
                  for (final option in _themeModeOptions)
                    DropdownMenuItem(
                      value: option.mode,
                      child: _themeModeLabel(option.icon, option.label),
                    ),
                ],
                onChanged: widget.themeController.selectMode,
              ),
              BubbleDropdownRow<AppThemeColor>(
                dropdownKey: const ValueKey('theme_color_dropdown'),
                leading: icon(SolarIconsBold.palette2, const Color(0xffc99242)),
                title: const Text('主题色'),
                pickerTitle: '主题色',
                value: savedColor,
                trailingIcon: SolarIconsOutline.altArrowRight,
                selectedChild: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: silk.accentGradient,
                        boxShadow: [
                          BoxShadow(color: silk.bgCell, spreadRadius: 1.5),
                          BoxShadow(
                            color: silk.accentSoftHover,
                            spreadRadius: 2.6,
                          ),
                          BoxShadow(
                            color: silk.accentGlow.withValues(alpha: 0.45),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(savedColor.label),
                  ],
                ),
                onPreview: widget.themeController.select,
                onCancel: () => widget.themeController.select(savedColor),
                items: AppThemeColor.values
                    .map(
                      (color) => DropdownMenuItem(
                        value: color,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: AppSilkColors.resolve(
                                  color,
                                  silk.brightness,
                                ).accentGradient,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: .45),
                                  width: 0.9,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(color.label),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                onChanged: widget.themeController.select,
              ),
              ...extraAppearanceRows,
            ],
          ),
          if (extraPlaybackRows.isNotEmpty || showAudioMixing) ...[
            const SizedBox(height: 22),
            AppSection(
              title: '播放',
              children: [
                ...extraPlaybackRows,
                if (showAudioMixing)
                  ListenableBuilder(
                    listenable: audioMixing,
                    builder: (context, _) => AppSwitchRow(
                      leading: icon(
                        SolarIconsBold.layers,
                        const Color(0xffcc676a),
                      ),
                      title: const Text('与其他应用同时播放'),
                      value: audioMixing.enabled,
                      onChanged: (value) async {
                        try {
                          await audioMixing.select(
                            value,
                            playing: music.player.playing,
                          );
                        } catch (_) {
                          if (context.mounted) {
                            GlobalNotifications.of(context)
                                .showMessage('设置播放方式失败，请重试');
                          }
                        }
                      },
                    ),
                  ),
              ],
            ),
          ],
          if (device.isPc &&
              (device.operatingSystem == 'windows' ||
                  device.operatingSystem == 'macos')) ...[
            const SizedBox(height: 22),
            const DesktopCloseSetting(),
          ],
          ...tailSections,
        ],
      );
    },
  );

  Widget aboutPage() => const AboutPage();
}

typedef _SettingsSection = ({
  String title,
  IconData icon,
  Color color,
  Widget Function() page,
});

/// Acoustic Silk atmospheric room wash backdrop matching H5 `.app-ambient-wash`.
class _SettingsAmbientBackdrop extends StatelessWidget {
  const _SettingsAmbientBackdrop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: silk.bg),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.64, -1.12),
                radius: 1.25,
                colors: [silk.accentMist, silk.accentMist.withValues(alpha: 0)],
                stops: const [0.0, 0.72],
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.68, -0.92),
                radius: 1.15,
                colors: [
                  silk.accentSoft.withValues(alpha: silk.isDark ? 0.14 : 0.08),
                  silk.accentSoft.withValues(alpha: 0),
                ],
                stops: const [0.0, 0.76],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _SplitSettings extends StatefulWidget {
  const _SplitSettings(
    this.sections, {
    required this.initialIndex,
    this.isPad = false,
  });
  final List<_SettingsSection> sections;
  final int initialIndex;
  final bool isPad;

  @override
  State<_SplitSettings> createState() => _SplitSettingsState();
}

class _SplitSettingsState extends State<_SplitSettings> {
  static const _itemHeight = 44.0;
  static const _itemGap = 3.0;
  static const _itemStride = _itemHeight + _itemGap;
  late int selected = widget.initialIndex;
  var navigator = GlobalKey<NavigatorState>();

  void select(int index) {
    if (selected == index) {
      navigator.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      selected = index;
      navigator = GlobalKey<NavigatorState>();
    });
  }

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final activeSection = widget.sections[selected];
    final topInset = MediaQuery.paddingOf(context).top;
    final hPad = widget.isPad ? 22.0 : 28.0;
    final gap = widget.isPad ? 18.0 : 24.0;

    return _SettingsAmbientBackdrop(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final targetRail = widget.isPad ? 224.0 : 228.0;
          final railWidth = (constraints.maxWidth * 0.28).clamp(
            188.0,
            targetRail,
          );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, topInset + 16, hPad, 24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: railWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          boxShadow: silk.isDark
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.40),
                                    blurRadius: 16,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : [
                                  BoxShadow(
                                    color: const Color(0xff18120c)
                                        .withValues(alpha: 0.06),
                                    blurRadius: 14,
                                    spreadRadius: -2,
                                    offset: const Offset(0, 4),
                                  ),
                                  BoxShadow(
                                    color: const Color(0xff18120c)
                                        .withValues(alpha: 0.04),
                                    blurRadius: 3,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                        ),
                        child: GlassCard(
                          radius: 22,
                          child: SingleChildScrollView(
                            primary: false,
                            padding: const EdgeInsets.all(10),
                            child: Stack(
                              children: [
                                AnimatedPositioned(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  left: 0,
                                  right: 0,
                                  top: selected * _itemStride,
                                  height: _itemHeight,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      key: const ValueKey(
                                        'settings_sidebar_indicator',
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: silk.navPillGradient,
                                        borderRadius: BorderRadius.circular(13),
                                        border: Border.all(
                                          color: silk.navPillBorder,
                                          width: 1.0,
                                        ),
                                        boxShadow: silk.navPillShadows,
                                      ),
                                    ),
                                  ),
                                ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final (index, section)
                                        in widget.sections.indexed) ...[
                                      if (index > 0)
                                        const SizedBox(height: _itemGap),
                                      SizedBox(
                                        height: _itemHeight,
                                        child: InsetGlassButton(
                                          selected: selected == index,
                                          border: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              13,
                                            ),
                                          ),
                                          onTap: () => select(index),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 11,
                                            ),
                                            child: Row(
                                              children: [
                                                SettingsIconBadge(
                                                  icon: section.icon,
                                                  color: section.color,
                                                  size: 28,
                                                  iconSize: 15,
                                                  radius: 8,
                                                ),
                                                const SizedBox(width: 11),
                                                Expanded(
                                                  child: Text(
                                                    section.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          selected == index
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      color: selected == index
                                                          ? silk.accentText
                                                          : silk.label2,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: NavigatorPopHandler<Object?>(
                        onPopWithResult: (result) =>
                            navigator.currentState?.pop(result),
                        child: Navigator(
                          key: navigator,
                          pages: [
                            MaterialPage<void>(
                              child: Scaffold(
                                backgroundColor: Colors.transparent,
                                body: _SettingsContent(
                                  title: activeSection.title,
                                  showHeader: true,
                                  child: activeSection.page(),
                                ),
                              ),
                            ),
                          ],
                          onDidRemovePage: (_) {},
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SettingsContent extends StatelessWidget {
  const _SettingsContent({
    required this.title,
    required this.child,
    this.showHeader = false,
  });

  final String title;
  final Widget child;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 16),
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.45,
                color: silk.label,
              ),
            ),
          ),
        Expanded(child: child),
      ],
    );
    if (showHeader) {
      return Material(type: MaterialType.transparency, child: body);
    }
    return _SettingsAmbientBackdrop(
      child: Material(type: MaterialType.transparency, child: body),
    );
  }
}
