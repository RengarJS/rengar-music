import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/portal_profile_page.dart';
import 'package:rengar_music/features/mini_player.dart' show PlayerGlassCard;
import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/features/glass_settings_page.dart';
import 'package:rengar_music/core/bubble_menu.dart';

import 'dart:async';

import 'package:rengar_music/core/source_files.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/features/settings_action.dart';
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
import 'package:rengar_music/features/data_management_page.dart';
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
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action ?? '继续导入'),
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
    try {
      String? importedId;
      final result = await music.importSource(
        fileBytes: fileBytes,
        chooseAdapter: (choices) async {
          if (!mounted) return null;
          return showDialog<MusicSource>(
            context: context,
            builder: (_) => AdapterChoiceDialog(adapters: choices),
          );
        },
        url: url,
        confirm: (manifest, existing) {
          importedId = manifest.id;
          return confirmSource(
            manifest,
            action: existing == null ? null : '替换',
            currentVersion: existing?.version,
          );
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (music.activationError(source) case final error?)
            Text('无法启用：$error'),
          for (final p in [?source.aggregate, ...source.platforms])
            ListTile(
              contentPadding: EdgeInsets.zero,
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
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
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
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
  }) {
    void returnHome() {
      final home = ModalRoute.of(context);
      if (home != null) {
        Navigator.of(routeContext).popUntil((route) => route == home);
      }
    }

    return NavbarLayout(
      tab: tab,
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
    '个人中心',
    () => const PortalProfilePage(),
    layout: PageLayout.navbar,
    showPlayer: false,
  );

  /// [layout] accepts default, navbar, a bool or per-device [DeviceLayout] values.
  Future<void> openPage(
    String title,
    Widget Function() content, {
    Object layout = true,
    bool showAppBar = true,
    bool slideUp = false,
    bool showPlayer = true,
    bool immersiveHeader = false,
  }) async {
    final navigation = DesktopNavigationScope.maybeOf(context);
    late final splitSettingsHandle = _SplitSettingsHandle();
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
          body: SafeArea(
            top: !immersiveHeader,
            child: body is _SplitSettings
                ? _SplitSettings(
                    body.sections,
                    handle: splitSettingsHandle,
                    navigation: navigation,
                  )
                : body,
          ),
        );
        return switch (DeviceLayout.resolve(layout, device.type)) {
          PageLayout.none => page,
          PageLayout.standard => DefaultLayout(child: page),
          PageLayout.navbar => _pageNavbar(
            routeContext,
            page,
            splitSettings: splitSettings,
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
    if (!music.canSearchCurrentPlatform) {
      openSearch();
      return;
    }
    _titleBar?.navigator?.popUntil((route) => route.isFirst);
    openSearch();
    final query = value.trim();
    if (query.isEmpty) {
      search.clear();
      music.clearSearch();
    } else {
      music.addSearchHistory(query);
      music.search(query);
    }
  }

  void openSearch() {
    if (_recommendationCategoryMenu.isOpen) _recommendationCategoryMenu.close();
    if (_recommendationChartMenu.isOpen) _recommendationChartMenu.close();
    if (!music.canSearchCurrentPlatform) {
      message('搜索插件未配置');
      return;
    }
    final device = ref.read(deviceInfoProvider);
    if (device.isPad || device.isPc) {
      _visitHome(tab, true);
      setState(() {
        searchMounted = true;
        showingSearch = true;
      });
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
        : '搜索插件未配置',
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
                    const SizedBox(width: 10),
                    InsetGlassIconButton(
                      tooltip: '设置',
                      onPressed: () =>
                          openPage('设置', settingsPage, showPlayer: false),
                      diameter: 46,
                      target: const Size.square(54),
                      icon: Icon(SolarIconsOutline.settings, size: 24),
                    ),
                  ],
                ),
                const SizedBox(height: 30),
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
                  final cards = <Widget>[
                    if (session != null) ...[
                      Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(SolarIconsOutline.history, size: 22),
                          ),
                          title: const Text('最近播放'),
                          subtitle: const Text('找回最近听过的歌曲'),
                          trailing: const Icon(
                            SolarIconsOutline.altArrowRight,
                            size: 20,
                          ),
                          onTap: () {
                            music.loadRecentPlays(force: true);
                            openPage(
                              '最近播放',
                              recentPlaysPage,
                              layout: const DeviceLayout(pc: PageLayout.navbar),
                              showAppBar: false,
                              immersiveHeader: true,
                            );
                          },
                        ),
                      ),
                      Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(SolarIconsOutline.ranking, size: 22),
                          ),
                          title: const Text('听歌排行'),
                          subtitle: const Text('查看常听的歌曲'),
                          trailing: const Icon(
                            SolarIconsOutline.altArrowRight,
                            size: 20,
                          ),
                          onTap: () {
                            music.loadPlayCounts(force: true);
                            openPage(
                              '听歌排行',
                              () => PlayRankingPage(
                                music: music,
                                wideLayout: sideNavigation,
                              ),
                              layout: const DeviceLayout(pc: PageLayout.navbar),
                              showAppBar: false,
                              immersiveHeader: true,
                            );
                          },
                        ),
                      ),
                    ],
                    Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(
                            SolarIconsOutline.downloadMinimalistic,
                            size: 22,
                          ),
                        ),
                        title: const Text('下载管理'),
                        subtitle: const Text('查看和管理下载'),
                        trailing: const Icon(
                          SolarIconsOutline.altArrowRight,
                          size: 20,
                        ),
                        onTap: () {
                          music.downloads.load();
                          openPage(
                            '下载管理',
                            () => DownloadsView(music: music),
                            layout: const DeviceLayout(pc: PageLayout.navbar),
                          );
                        },
                      ),
                    ),
                  ];
                  return Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      for (final card in cards)
                        SizedBox(width: width, child: card),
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
                    if (songs.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => GlassAlertDialog(
                              title: const Text('清空最近播放？'),
                              content: const Text('将清空云端最近播放记录，不会影响听歌排行。'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('清空'),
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
                        child: const Text('清空'),
                      ),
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
  Widget sourcePage() => ListView(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
    children: [
      SettingsAction(
        child: FilledButton.icon(
          onPressed: chooseSourceImport,
          icon: const Icon(SolarIconsOutline.addCircle, size: 20),
          label: const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('导入插件'),
          ),
        ),
      ),
      const SizedBox(height: 24),

      if (music.sources.isEmpty)
        const EmptyStateView(
          icon: SolarIconsOutline.widgetAdd,
          title: '还没有插件',
          subtitle: '导入音源插件即可搜索、发现和播放音乐',
          framed: true,
        ),
      ...music.sources.map((source) {
        final adapter = source.adapterId == null
            ? null
            : music.sources
                  .where((s) => s.isAdapter && s.pluginId == source.adapterId)
                  .firstOrNull;
        final scheme = Theme.of(context).colorScheme;
        return GestureDetector(
          onSecondaryTapDown: (details) =>
              showSourceMenu(source, details.globalPosition, haptic: false),
          onLongPressStart: (details) =>
              showSourceMenu(source, details.globalPosition),
          child: GlassCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          source.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (source.version.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 96),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            source.version,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                      Builder(
                        builder: (buttonContext) => IconButton(
                          tooltip: '插件操作',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            SolarIconsOutline.menuDots,
                            size: 22,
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
                    Text(
                      adapter == null
                          ? '适配器：${source.adapterId}（未安装）'
                          : '适配器：${adapter.name}（${adapter.pluginId}）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (source.isAdapter)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Text('协议适配器'),
                        )
                      else
                        TextButton(
                          onPressed: () => showCapabilities(source),
                          child: Text(pluginType(source.platforms)),
                        ),
                      Expanded(
                        child: Text(
                          source.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (!source.isAdapter)
                        Semantics(
                          label: source.name,
                          child: Switch(
                            key: ValueKey('plugin-switch-${source.id}'),
                            value: music.pluginEnabled(source),
                            onChanged: (value) => togglePlugin(source, value),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    ],
  );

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
        builder: (_, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final provider in platforms)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  provider.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: BubbleMenuButton<String>(
                  tooltip: '选择${provider.name}音质',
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
                        ),
                      ),
                      const Icon(SolarIconsOutline.altArrowDown, size: 19),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('完成'),
        ),
      ],
    ),
  );

  Widget lyricsSettings(DesktopLyrics lyrics) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
    child: GlassCard(child: DesktopLyricsSettings(lyrics: lyrics)),
  );

  Widget playbackSettings() => ValueListenableBuilder(
    valueListenable: DuoMode.buttons,
    builder: (context, buttons, _) {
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
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          GlassCard(
            child: Column(
              children: [
                ValueListenableBuilder(
                  valueListenable: DuoMode.style,
                  builder: (context, style, _) => ListTile(
                    title: const Text('播放页样式'),
                    trailing: BubbleDropdown<PlayerStyle>(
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
                ),

                SwitchListTile(
                  title: const Text('自动隐藏按钮'),
                  value: buttons.enabled,
                  onChanged: (enabled) =>
                      save((enabled: enabled, seconds: buttons.seconds)),
                ),
                if (buttons.enabled)
                  ListTile(
                    title: const Text('无操作后隐藏'),
                    trailing: BubbleDropdown<int>(
                      value: buttons.seconds,
                      items: [
                        for (final seconds in DuoMode.delays)
                          DropdownMenuItem(
                            value: seconds,
                            child: Text('$seconds 秒'),
                          ),
                      ],
                      onChanged: (seconds) =>
                          save((enabled: true, seconds: seconds)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget settingsPage() {
    final device = ref.read(deviceInfoProvider);
    final lyrics = DesktopLyricsScope.maybeOf(context);
    final sections = <_SettingsSection>[
      (
        title: '我的资料',
        icon: Icons.person,
        color: const Color(0xff8b68d8),
        page: () => const PortalProfilePage(),
      ),
      (
        title: '播放管理',
        icon: SolarIconsBold.musicNoteSlider,
        color: const Color(0xff007aff),
        page: playbackSettings,
      ),
      (
        title: '液态玻璃',
        icon: SolarIconsBold.layers,
        color: const Color(0xff32ade6),
        page: () => const GlassSettingsPage(),
      ),
      if (lyrics != null)
        (
          title: '桌面歌词设置',
          icon: SolarIconsBold.subtitles,
          color: const Color(0xff9b51e0),
          page: () => lyricsSettings(lyrics),
        ),
      (
        title: '插件管理',
        icon: SolarIconsBold.widgetAdd,
        color: const Color(0xff1683e8),
        page: sourcePage,
      ),
      (
        title: '错误日志',
        icon: SolarIconsBold.dangerCircle,
        color: const Color(0xffe58530),
        page: () => const DiagnosticLogPage(),
      ),
      (
        title: '数据管理',
        icon: SolarIconsBold.database,
        color: const Color(0xff35a072),
        page: () => DataManagementPage(
          music: music,
          themeController: widget.themeController,
        ),
      ),
      (
        title: '音乐缓存管理',
        icon: SolarIconsBold.broom,
        color: const Color(0xffe0565b),
        page: () => AudioCachePage(cache: music.audioCache),
      ),
      (
        title: '关于 RengarMusic',
        icon: SolarIconsBold.infoCircle,
        color: const Color(0xff4a7ceb),
        page: aboutPage,
      ),
    ];
    if (device.isPad || device.isPc) {
      return _SplitSettings([
        (
          title: '通用',
          icon: SolarIconsBold.settings,
          color: const Color(0xff7e828f),
          page: generalSettings,
        ),
        ...sections,
      ]);
    }
    return _SettingsContent(
      title: '设置',
      icon: SolarIconsBold.settings,
      color: const Color(0xff7e828f),
      child: generalSettings([
        for (final section in sections) ...[
          const SizedBox(height: 8),
          GlassCard(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: SettingsIconBadge(
                icon: section.icon,
                color: section.color,
              ),
              title: Text(section.title),
              trailing: const Icon(SolarIconsOutline.altArrowRight, size: 20),
              onTap: () => openPage(
                section.page == aboutPage ? '关于' : section.title,
                () => _SettingsContent(
                  title: section.title,
                  icon: section.icon,
                  color: section.color,
                  child: section.page(),
                ),
                showPlayer: false,
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget generalSettings([List<Widget> links = const []]) => ListenableBuilder(
    listenable: widget.themeController,
    builder: (context, _) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final device = ref.read(deviceInfoProvider);
      final wide = device.isPad || device.isPc;
      final cardColor = colors.surfaceContainerLow;

      Widget icon(IconData data, Color color) =>
          SettingsIconBadge(icon: data, color: color);

      Widget group(List<Widget> children) => GlassCard(
        margin: EdgeInsets.zero,
        color: cardColor,
        child: Column(
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 64, right: 16),
                  child: Divider(height: 1, color: colors.outlineVariant),
                ),
              child,
            ],
          ],
        ),
      );

      return LayoutBuilder(
        builder: (context, constraints) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wide) ...[
                      GlassCard(
                        margin: EdgeInsets.zero,
                        color: cardColor,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: constraints.maxHeight < 500
                              ? Row(
                                  children: [
                                    icon(
                                      SolarIconsBold.settings,
                                      const Color(0xff7e828f),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Text(
                                        '通用',
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    icon(
                                      SolarIconsBold.settings,
                                      const Color(0xff7e828f),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      '通用',
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '管理外观、播放和应用偏好设置。',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    group([
                      ListTile(
                        leading: icon(
                          SolarIconsBold.moonStars,
                          const Color(0xff5856d6),
                        ),
                        title: const Text('外观'),
                        trailing: BubbleDropdown<ThemeMode>(
                          key: const ValueKey('theme_mode_dropdown'),
                          value: widget.themeController.mode,
                          items: [
                            for (final option in _themeModeOptions)
                              DropdownMenuItem(
                                value: option.mode,
                                child: _themeModeLabel(
                                  option.icon,
                                  option.label,
                                ),
                              ),
                          ],
                          onChanged: (mode) {
                            widget.themeController.selectMode(mode);
                          },
                        ),
                      ),
                      ListTile(
                        leading: icon(
                          SolarIconsBold.palette2,
                          const Color(0xffff9500),
                        ),
                        title: const Text('主题色'),
                        trailing: BubbleDropdown<AppThemeColor>(
                          key: const ValueKey('theme_color_dropdown'),
                          value: widget.themeController.color,
                          items: AppThemeColor.values
                              .map(
                                (color) => DropdownMenuItem(
                                  value: color,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(
                                        radius: 7,
                                        backgroundColor: color.seed,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(color.label),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (color) {
                            widget.themeController.select(color);
                          },
                        ),
                      ),
                    ]),
                    if ([
                      'ios',
                      'android',
                    ].contains(device.operatingSystem)) ...[
                      const SizedBox(height: 20),
                      group([
                        ListenableBuilder(
                          listenable: audioMixing,
                          builder: (context, _) => SwitchListTile(
                            secondary: icon(
                              SolarIconsBold.layers,
                              const Color(0xffff3b30),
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
                      ]),
                    ],
                    if (device.isPc &&
                        (device.operatingSystem == 'windows' ||
                            device.operatingSystem == 'macos')) ...[
                      const SizedBox(height: 16),
                      const DesktopCloseSetting(),
                    ],
                    ...links,
                  ],
                ),
              ),
            ),
          ],
        ),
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

class _SplitSettingsHandle {
  _SplitSettingsState? current;
}

class _SplitSettings extends StatefulWidget {
  const _SplitSettings(this.sections, {this.navigation, this.handle});
  final List<_SettingsSection> sections;
  final DesktopNavigation? navigation;
  final _SplitSettingsHandle? handle;

  @override
  State<_SplitSettings> createState() => _SplitSettingsState();
}

class _SplitSettingsState extends State<_SplitSettings> {
  int selected = 0;
  var navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.handle?.current = this;
  }

  @override
  void dispose() {
    if (widget.handle?.current == this) widget.handle?.current = null;
    super.dispose();
  }

  void select(int index, {bool record = true}) {
    if (selected == index) {
      navigator.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    if (record) {
      final handle = widget.handle;
      final previous = selected;
      widget.navigation?.visitWithinPage(
        () => handle?.current?.select(previous, record: false),
        () => handle?.current?.select(index, record: false),
      );
    }
    setState(() {
      selected = index;
      navigator = GlobalKey<NavigatorState>();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final activeSection = widget.sections[selected];
    return LayoutBuilder(
      builder: (context, constraints) => ColoredBox(
        color: colors.surface,
        child: Row(
          children: [
            Container(
              width: (constraints.maxWidth * .3).clamp(184.0, 300.0),
              margin: const EdgeInsets.fromLTRB(12, 8, 0, 12),
              child: Material(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: AppGlass(
                  radius: 24,
                  panel: true,
                  child: ListView(
                    primary: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 16,
                    ),
                    children: [
                      for (final (index, section) in widget.sections.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                            ),
                            minLeadingWidth: 32,
                            horizontalTitleGap: 12,
                            leading: SettingsIconBadge(
                              icon: section.icon,
                              color: section.color,
                            ),
                            title: Text(section.title),
                            selected: selected == index,
                            selectedColor: colors.primary,
                            selectedTileColor: colors.surfaceContainerHighest,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            onTap: () => select(index),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: NavigatorPopHandler<Object?>(
                onPopWithResult: (result) =>
                    navigator.currentState?.pop(result),
                child: Navigator(
                  key: navigator,
                  pages: [
                    MaterialPage<void>(
                      child: Scaffold(
                        backgroundColor: colors.surface,
                        body: selected == 0
                            ? activeSection.page()
                            : _SettingsContent(
                                title: activeSection.title,
                                icon: activeSection.icon,
                                color: activeSection.color,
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
    );
  }
}

class _SettingsContent extends StatelessWidget {
  const _SettingsContent({
    required this.title,
    required this.icon,
    required this.color,
    required this.child,
    this.showHeader = false,
  });

  final String title;
  final IconData icon;
  final Color color;
  final Widget child;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cardColor = colors.surfaceContainerLow;
    return Theme(
      data: theme.copyWith(
        cardTheme: CardThemeData(
          color: cardColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
        ),
      ),
      child: Material(
        color: colors.surface,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                if (showHeader)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: GlassCard(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            SettingsIconBadge(icon: icon, color: color),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                title,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
