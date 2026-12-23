import 'dart:async';

import 'package:rengar_music/core/source_files.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/context_menu.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/duo_mode.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/audio_mixing.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:rengar_music/features/desktop_lyrics_settings.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/data_management_page.dart';
import 'package:rengar_music/features/diagnostic_log_page.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/features/mini_player.dart';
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

part 'home_sidebar.dart';

const _themeModeOptions = [
  (mode: ThemeMode.system, icon: Icons.brightness_auto_outlined, label: '跟随系统'),
  (mode: ThemeMode.light, icon: Icons.light_mode_outlined, label: '浅色模式'),
  (mode: ThemeMode.dark, icon: Icons.dark_mode_outlined, label: '深色模式'),
];

Widget _themeModeLabel(IconData icon, String label) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [Icon(icon, size: 18), const SizedBox(width: 8), Text(label)],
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
  });
  final AppThemeController themeController;
  final Future<void>? Function()? startupInitialization;
  @override
  ConsumerState<MusicHome> createState() => _MusicHomeState();
}

class _MusicHomeState extends ConsumerState<MusicHome> {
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
  final search = TextEditingController();
  final _recommendationCategoryMenu = MenuController();
  final _recommendationChartMenu = MenuController();
  DesktopLyrics? _desktopLyrics;
  StreamSubscription<void>? _desktopLyricsSettingsRequests;
  bool _desktopLyricsSettingsOpen = false;
  MusicController get music => ref.read(musicControllerProvider);

  @override
  void initState() {
    super.initState();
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
    _desktopLyricsSettingsRequests?.cancel();
    _sourceFiles.dispose();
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
          builder: (ctx) => AlertDialog(
            title: Text(action == '更新' ? '发现音源更新' : '外部音源安全提示'),
            content: SingleChildScrollView(
              child: Text(
                '${action == null ? '' : '当前版本：${currentVersion?.isNotEmpty == true ? currentVersion : '未知'}\n新版本：${manifest.version.isNotEmpty ? manifest.version : '未知'}\n\n'}${manifest.name}（${manifest.id}）\n此插件会运行 JavaScript，可使用搜索词和资源编号发起网络请求。请只安装信任的插件。',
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
      final result = await music.importSource(
        fileBytes: fileBytes,
        url: url,
        confirm: (manifest, existing) => confirmSource(
          manifest,
          action: existing == null ? null : '替换',
          currentVersion: existing?.version,
        ),
      );
      if (result == SourceImportResult.imported) message('音源已导入');
      if (result == SourceImportResult.replaced) message('音源已替换');
      if (result == SourceImportResult.sameVersion) message('该版本音源已导入');
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message(url == null ? '导入失败，请选择有效的音源文件' : '导入失败，请检查音源地址后重试');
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
    if (!automatic) notifications.showProgress('正在检查音源更新…');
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
            notifications.showProgress('正在更新音源…');
            showingProgress = true;
            acceptedUpdate = true;
            return true;
          }
          return false;
        },
      );
      if (result == SourceUpdateResult.updated) message('音源已更新');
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

  Future<void> showSourceMenu(
    MusicSource source,
    Offset position, {
    bool haptic = true,
  }) async {
    if (haptic) HapticFeedback.mediumImpact();
    final action = await showContextMenu<String>(
      context: context,
      globalPosition: position,
      items: const [
        PopupMenuItem(
          value: 'update',
          child: Row(
            children: [
              Icon(Icons.system_update_alt_rounded),
              SizedBox(width: 12),
              Text('更新音源'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline_rounded),
              SizedBox(width: 12),
              Text('删除音源'),
            ],
          ),
        ),
      ],
    );
    if (!mounted) return;
    if (action == 'update') {
      await updateSource(source);
      return;
    }
    if (action != 'delete') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除音源？'),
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
    if (confirmed == true) await music.removeSource(source);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(musicControllerProvider);
    final device = ref.watch(deviceInfoProvider);
    final useSideNavigation = device.isPad || device.isPc;
    final extendSideNavigation = MediaQuery.sizeOf(context).width >= 800;
    return PageScaffoldMessenger(
      messengerKey: _messengerKey,
      child: Builder(
        builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          void selectTab(int value) {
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
              BackToTop(child: recommendPage(useSideNavigation)),
              BackToTop(child: playlistPage(useSideNavigation)),
              BackToTop(child: profilePage(useSideNavigation)),
            ],
          );
          final showPlayer =
              music.current != null || music.resolvingSong != null;
          return PopScope(
            canPop: !useSideNavigation || !showingSearch,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop && showingSearch) closeSearch();
            },
            child: Scaffold(
              body: useSideNavigation
                  ? Row(
                      children: [
                        SafeArea(
                          right: false,
                          minimum: const EdgeInsets.only(left: 12),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(end: extendSideNavigation ? 80 : 0),
                            duration: kThemeAnimationDuration,
                            curve: Curves.easeInOut,
                            builder: (context, indicatorExtension, _) =>
                                MusicSidebarNavigation(
                                  selectedIndex: tab,
                                  onDestinationSelected: selectTab,
                                  themeController: widget.themeController,
                                  onSearch: openSearch,
                                  onSettings: () => openPage(
                                    '设置',
                                    settingsPage,
                                    showPlayer: false,
                                  ),
                                  extended: extendSideNavigation,
                                  width: 56 + indicatorExtension * (88 / 80),
                                  indicatorExtension: indicatorExtension,
                                ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(
                                child: SafeArea(
                                  left: false,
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
                                                child: MusicSearchPage(
                                                  music: music,
                                                  controller: search,
                                                  onCancel: closeSearch,
                                                  wideLayout: true,
                                                  active: showingSearch,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (showPlayer)
                                SafeArea(
                                  top: false,
                                  left: false,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: MusicMiniPlayer(
                                      music: music,
                                      wideLayout: true,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : SafeArea(child: pages),
              bottomNavigationBar: useSideNavigation
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showPlayer) MusicMiniPlayer(music: music),
                        NavigationBar(
                          selectedIndex: tab,
                          onDestinationSelected: selectTab,
                          destinations: const [
                            NavigationDestination(
                              icon: Icon(Icons.explore_outlined),
                              selectedIcon: Icon(Icons.explore_rounded),
                              label: '发现',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.library_music_outlined),
                              selectedIcon: Icon(Icons.library_music_rounded),
                              label: '歌单',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.person_outline_rounded),
                              selectedIcon: Icon(Icons.person_rounded),
                              label: '我的',
                            ),
                          ],
                        ),
                      ],
                    ),
              backgroundColor: scheme.surface,
            ),
          );
        },
      ),
    );
  }

  Future<void> openPage(
    String title,
    Widget Function() content, {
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
        return MusicPageScaffold(
          music: music,
          showPlayer: showPlayer,
          wideLayout: wideLayout,
          appBar: showAppBar
              ? musicAppBar(
                  routeContext,
                  title: title,
                  style: splitSettings
                      ? MusicAppBarStyle.splitSettings
                      : MusicAppBarStyle.standard,
                )
              : null,
          body: SafeArea(top: !immersiveHeader, child: body),
        );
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

  void openSearch() {
    if (_recommendationCategoryMenu.isOpen) _recommendationCategoryMenu.close();
    if (_recommendationChartMenu.isOpen) _recommendationChartMenu.close();
    if (music.searchProviders.isNotEmpty &&
        !music.searchProviders.any((p) => p.id == music.selectedProvider)) {
      unawaited(music.selectProvider(music.searchProviders.first.id));
    }
    final device = ref.read(deviceInfoProvider);
    if (device.isPad || device.isPc) {
      setState(() {
        searchMounted = true;
        showingSearch = true;
      });
    } else {
      openPage('搜索音乐', searchPage, showAppBar: false, slideUp: true);
    }
  }

  void closeSearch() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => showingSearch = false);
  }

  Widget searchEntry({
    bool showAppLogo = false,
    bool discovery = false,
    ValueChanged<String>? onPlatformSelected,
  }) => MusicSearchBar(
    providers: [
      ...music.searchProviders,
      if (discovery)
        ...music.recommendationProviders.where((p) => !p.canSearch),
    ],
    selectedProvider: music.selectedProvider,
    onPlatformSelected: onPlatformSelected ?? music.selectProvider,
    onTap: showAppLogo ? null : openSearch,
    showAppLogo: showAppLogo,
    hintText: showAppLogo ? '音乐，让每一刻更动听' : '搜索歌曲或歌手',
  );

  Widget recommendPage(bool sideNavigation) => Recommendations(
    music: music,
    leftPadding: sideNavigation ? 12 : 24,
    wideLayout: sideNavigation,
    searchActive: showingSearch,
    categoryMenu: _recommendationCategoryMenu,
    chartMenu: _recommendationChartMenu,
    searchBarBuilder: (onPlatformSelected) => searchEntry(
      showAppLogo: music.selectedSource == null,
      discovery: true,
      onPlatformSelected: onPlatformSelected,
    ),
  );

  Widget playlistPage(bool sideNavigation) => LayoutBuilder(
    builder: (context, constraints) => CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(sideNavigation ? 12 : 24, 16, 24, 32),
          sliver: SliverList.list(
            children: [
              searchEntry(),
              const SizedBox(height: 30),
              LocalPlaylists(music: music, wideLayout: sideNavigation),
            ],
          ),
        ),
      ],
    ),
  );

  Widget profilePage(bool sideNavigation) => LayoutBuilder(
    builder: (context, constraints) => CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(sideNavigation ? 12 : 24, 16, 24, 32),
          sliver: SliverList.list(
            children: [
              Row(
                children: [
                  Expanded(child: searchEntry()),
                  const SizedBox(width: 10),
                  IconButton(
                    tooltip: '设置',
                    onPressed: () =>
                        openPage('设置', settingsPage, showPlayer: false),
                    icon: const Icon(Icons.settings_outlined),
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: .55),
                      minimumSize: const Size(54, 54),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 30),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = sideNavigation && constraints.maxWidth >= 680
                      ? ((constraints.maxWidth + 12) / 340).floor()
                      : 1;
                  final width =
                      (constraints.maxWidth - 12 * (columns - 1)) / columns;
                  final cards = <Widget>[
                    Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.history_rounded),
                        ),
                        title: const Text('最近播放'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          music.loadRecentPlays();
                          openPage(
                            '最近播放',
                            recentPlaysPage,
                            showAppBar: false,
                            immersiveHeader: true,
                          );
                        },
                      ),
                    ),
                    Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.leaderboard_rounded),
                        ),
                        title: const Text('听歌排行'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          music.loadPlayCounts();
                          openPage(
                            '听歌排行',
                            () => PlayRankingPage(
                              music: music,
                              wideLayout: sideNavigation,
                            ),
                            showAppBar: false,
                            immersiveHeader: true,
                          );
                        },
                      ),
                    ),
                    Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.download_rounded),
                        ),
                        title: const Text('下载管理'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          music.downloads.load();
                          openPage('下载管理', () => DownloadsView(music: music));
                        },
                      ),
                    ),
                  ];
                  return Wrap(
                    spacing: 12,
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
      ],
    ),
  );

  Widget recentPlaysPage() {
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
        const CollapsingTitleAppBar(title: '最近播放'),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          sliver: SliverList.list(
            children: [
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
                  FilledButton.icon(
                    onPressed: songs.isEmpty
                        ? null
                        : () => music.play(songs.first, songs: songs),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('播放全部'),
                  ),
                ],
              ),
              if (songs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: Text('还没有播放记录，去听听喜欢的音乐吧。')),
                )
              else if (device.isPad || device.isPc)
                SongListLayout(children: songs.map(songTile).toList())
              else
                ...songs.map(songTile),
            ],
          ),
        ),
      ],
    );
  }

  Widget searchPage() =>
      MusicSearchPage(music: music, controller: search, animateEntry: true);
  Widget sourcePage() => ListView(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
    children: [
      FilledButton.icon(
        onPressed: chooseSourceImport,
        icon: const Icon(Icons.add_rounded),
        label: const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Text('导入音源'),
        ),
      ),
      const SizedBox(height: 24),
      if (music.sources.isEmpty)
        empty(Icons.library_music_outlined, '还没有音源')
      else
        ...music.sources.map((source) {
          final selected = music.selectedSource?.id == source.id;
          final scheme = Theme.of(context).colorScheme;
          final device = ref.read(deviceInfoProvider);
          final wideLayout = device.isPad || device.isPc;
          return Semantics(
            selected: selected,
            child: GestureDetector(
              onTap: source.pluginId.isNotEmpty && !selected
                  ? () => music.selectSource(source)
                  : null,
              onSecondaryTapDown: (details) =>
                  showSourceMenu(source, details.globalPosition, haptic: false),
              onLongPressStart: (details) =>
                  showSourceMenu(source, details.globalPosition),
              child: Card(
                color: selected ? scheme.primaryContainer : null,
                shape: selected
                    ? RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: scheme.primary),
                      )
                    : null,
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
                                color: selected
                                    ? scheme.primary.withValues(alpha: 0.12)
                                    : scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                source.version,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: selected
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ],
                          if (wideLayout)
                            Builder(
                              builder: (buttonContext) => IconButton(
                                tooltip: '音源操作',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.more_horiz_rounded),
                                onPressed: () {
                                  final box =
                                      buttonContext.findRenderObject()
                                          as RenderBox;
                                  showSourceMenu(
                                    source,
                                    box.localToGlobal(
                                      Offset(0, box.size.height),
                                    ),
                                    haptic: false,
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              source.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          if (selected)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '当前',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: scheme.primary),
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
      if (music.selectedSource case final source?) ...[
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('平台默认音质', style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: 8),
        if (source.platforms.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 12),
            child: Text('该音源未声明平台'),
          )
        else
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final provider in source.platforms)
                  ListTile(
                    leading: PlatformIcon(id: provider.id),
                    title: Text(
                      provider.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: music.qualityForPlatform(source, provider) != null
                        ? PopupMenuButton<String>(
                            tooltip: '选择${provider.name}音质',
                            initialValue: music.qualityForPlatform(
                              source,
                              provider,
                            ),
                            onSelected: (value) => music.selectPlatformQuality(
                              source,
                              provider,
                              value,
                            ),
                            itemBuilder: (context) => provider.qualities
                                .map(
                                  (value) => PopupMenuItem(
                                    value: value,
                                    child: Text(provider.qualityNames[value]!),
                                  ),
                                )
                                .toList(),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 12,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 100,
                                    ),
                                    child: Text(
                                      provider.qualityNames[music
                                          .qualityForPlatform(
                                            source,
                                            provider,
                                          )]!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const Icon(Icons.arrow_drop_down_rounded),
                                ],
                              ),
                            ),
                          )
                        : Text(
                            '未提供音质',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                  ),
              ],
            ),
          ),
      ],
    ],
  );
  Widget lyricsSettings(DesktopLyrics lyrics) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
    child: Card(child: DesktopLyricsSettings(lyrics: lyrics)),
  );

  Widget settingsPage() {
    final device = ref.read(deviceInfoProvider);
    final lyrics = DesktopLyricsScope.maybeOf(context);
    final sections = <_SettingsSection>[
      if (lyrics != null)
        ('桌面歌词设置', Icons.lyrics_outlined, () => lyricsSettings(lyrics)),
      ('音源与音质', Icons.graphic_eq_rounded, sourcePage),
      ('错误日志', Icons.article_outlined, () => const DiagnosticLogPage()),
      (
        '数据管理',
        Icons.storage_outlined,
        () => DataManagementPage(
          music: music,
          themeController: widget.themeController,
        ),
      ),
      (
        '音乐缓存管理',
        Icons.cleaning_services_outlined,
        () => AudioCachePage(cache: music.audioCache),
      ),
      ('关于 RengarMusic', Icons.info_outline_rounded, aboutPage),
    ];
    if (device.isPad || device.isPc) {
      return _SplitSettings([
        ('通用', Icons.tune_rounded, generalSettings),
        ...sections,
      ]);
    }
    return generalSettings([
      for (final (title, icon, page) in sections) ...[
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: Icon(icon),
            title: Text(title),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage(
              page == aboutPage ? '关于' : title,
              page,
              showPlayer: false,
            ),
          ),
        ),
      ],
    ]);
  }

  Widget generalSettings([List<Widget> links = const []]) => ListenableBuilder(
    listenable: widget.themeController,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.brightness_6_outlined),
            title: const Text('外观'),
            trailing: DropdownButtonHideUnderline(
              child: DropdownButton<ThemeMode>(
                key: const ValueKey('theme_mode_dropdown'),
                dropdownColor: Theme.of(context).popupMenuTheme.color,
                value: widget.themeController.mode,
                items: [
                  for (final option in _themeModeOptions)
                    DropdownMenuItem(
                      value: option.mode,
                      child: _themeModeLabel(option.icon, option.label),
                    ),
                ],
                onChanged: (mode) {
                  if (mode != null) widget.themeController.selectMode(mode);
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('主题色'),
            trailing: DropdownButtonHideUnderline(
              child: DropdownButton<AppThemeColor>(
                key: const ValueKey('theme_color_dropdown'),
                dropdownColor: Theme.of(context).popupMenuTheme.color,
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
                  if (color != null) widget.themeController.select(color);
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder(
          valueListenable: DuoMode.enabled,
          builder: (context, enabled, _) => Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.view_carousel_outlined),
              title: const Text('iphone duo播放页'),
              value: enabled,
              onChanged: (value) async {
                try {
                  await DuoMode.save(value);
                } catch (_) {
                  if (context.mounted) {
                    GlobalNotifications.of(context)
                        .showMessage('保存 iphone duo播放页失败，请重试');
                  }
                }
              },
            ),
          ),
        ),
        if ([
          'ios',
          'android',
        ].contains(ref.read(deviceInfoProvider).operatingSystem)) ...[
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: audioMixing,
            builder: (context, _) => Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.library_music_outlined),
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
          ),
        ],
        if (ref.read(deviceInfoProvider).isPc &&
            (ref.read(deviceInfoProvider).operatingSystem == 'windows' ||
                ref.read(deviceInfoProvider).operatingSystem == 'macos')) ...[
          const SizedBox(height: 8),
          const DesktopCloseSetting(),
        ],
        ...links,
      ],
    ),
  );

  Widget aboutPage() => const AboutPage();

  Widget empty(
    IconData icon,
    String title, {
    VoidCallback? action,
    String? actionLabel,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 12),
    child: Column(
      children: [
        Icon(
          icon,
          size: 42,
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .7),
        ),
        const SizedBox(height: 18),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        if (action != null)
          TextButton(onPressed: action, child: Text(actionLabel!)),
      ],
    ),
  );
}

typedef _SettingsSection = (String, IconData, Widget Function());

class _SplitSettings extends StatefulWidget {
  const _SplitSettings(this.sections);
  final List<_SettingsSection> sections;

  @override
  State<_SplitSettings> createState() => _SplitSettingsState();
}

class _SplitSettingsState extends State<_SplitSettings> {
  int selected = 0;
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
    final colors = Theme.of(context).colorScheme;
    final (title, _, page) = widget.sections[selected];
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          SizedBox(
            width: (constraints.maxWidth * .3).clamp(184.0, 300.0),
            child: Material(
              color: colors.surface,
              child: ListView(
                primary: false,
                padding: const EdgeInsets.all(10),
                children: [
                  for (final (index, section) in widget.sections.indexed)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      minLeadingWidth: 24,
                      horizontalTitleGap: 10,
                      leading: Icon(section.$2, size: 21),
                      title: Text(section.$1),
                      selected: selected == index,
                      selectedColor: colors.onPrimaryContainer,
                      selectedTileColor: colors.primaryContainer,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      onTap: () => select(index),
                    ),
                ],
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: NavigatorPopHandler<Object?>(
              onPopWithResult: (result) => navigator.currentState?.pop(result),
              child: Navigator(
                key: navigator,
                pages: [
                  MaterialPage<void>(
                    child: Scaffold(
                      appBar: musicAppBar(
                        context,
                        title: title,
                        style: MusicAppBarStyle.section,
                      ),
                      body: page(),
                    ),
                  ),
                ],
                onDidRemovePage: (_) {},
              ),
            ),
          ),
        ],
      ),
    );
  }
}
