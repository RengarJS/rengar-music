import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/features/desktop_lyrics_settings.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/quality_display.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/app_bar_back_button.dart';
import 'package:rengar_music/features/data_management_page.dart';
import 'package:rengar_music/features/collapsing_title_app_bar.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/app_theme.dart';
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
import 'package:rengar_music/features/search_page.dart';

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
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  bool importingSource = false;
  bool clearingAudioCache = false;
  final search = TextEditingController();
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
      final source = music.selectedSource;
      if (source != null) await updateSource(source, automatic: true);
    } catch (_) {
      // Startup and update checks must not interrupt normal app use.
    }
  }

  @override
  void dispose() {
    _desktopLyricsSettingsRequests?.cancel();
    search.dispose();
    super.dispose();
  }

  void message(String text) {
    if (mounted) {
      GlobalNotifications.of(context).showMessage(text);
    }
  }

  Future<void> clearAudioCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空音乐缓存？'),
        content: const Text('清空后，播放过的音乐需要重新加载。已下载的歌曲不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || clearingAudioCache) return;
    setState(() => clearingAudioCache = true);
    try {
      await music.audioCache.clear();
      message('音乐缓存已清空');
    } catch (_) {
      message('清空音乐缓存失败，请重试');
    } finally {
      if (mounted) setState(() => clearingAudioCache = false);
    }
  }

  Future<bool> confirmSource(
    CeruManifest manifest, {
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
                '${action == null ? '' : '当前版本：${currentVersion?.isNotEmpty == true ? currentVersion : '未知'}\n新版本：${manifest.version.isNotEmpty ? manifest.version : '未知'}\n\n'}音源“${manifest.name}”来自外部，其安全性未知。音源在使用时可能发起网络请求，请仅导入信任的来源，注意保护个人信息。\n\n文件格式校验通过不代表音源安全，请谨慎使用。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action == null ? '继续导入' : '继续$action'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> importSource() async {
    if (importingSource) return;
    importingSource = true;
    try {
      final result = await music.importSource(
        confirmReplacement: (existing, incoming, isLower) async {
          if (!mounted) return false;
          return await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(isLower ? '导入较旧版本？' : '无法比较版本'),
                  content: Text(
                    '当前版本：${existing.version.isNotEmpty ? existing.version : '未知'}\n'
                    '导入版本：${incoming.version.isNotEmpty ? incoming.version : '未知'}\n\n'
                    '${isLower ? '导入的音源版本较低，是否替换当前音源？' : '无法确定版本先后，是否替换当前音源？'}',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('替换'),
                    ),
                  ],
                ),
              ) ??
              false;
        },
      );
      if (result == SourceImportResult.imported) message('音源已导入');
      if (result == SourceImportResult.replaced) message('音源已替换');
      if (result == SourceImportResult.sameVersion) message('该版本音源已导入');
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message('导入失败，请选择有效的音源文件');
    } finally {
      importingSource = false;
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
    } on CeruPluginException {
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
    }
  }

  Future<void> showSourceMenu(
    MusicSource source,
    Offset position, {
    bool haptic = true,
  }) async {
    if (haptic) HapticFeedback.mediumImpact();
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(position, position),
        Offset.zero & overlay.size,
      ),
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

  Future<void> play(Song song) => music.play(song, songs: music.results);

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
            setState(() {
              tab = value;
              showingSearch = false;
            });
          }

          final pages = IndexedStack(
            index: tab,
            children: [
              recommendPage(useSideNavigation),
              playlistPage(useSideNavigation),
              profilePage(useSideNavigation),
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
                                  child: showingSearch
                                      ? MusicSearchPage(
                                          music: music,
                                          controller: search,
                                          onCancel: closeSearch,
                                          wideLayout: true,
                                        )
                                      : pages,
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
        return MusicPageScaffold(
          music: music,
          showPlayer: showPlayer,
          wideLayout: wideLayout,
          appBar: showAppBar
              ? AppBar(
                  title: Text(title),
                  leading: appBarBackButton(routeContext),
                )
              : null,
          body: SafeArea(
            top: !immersiveHeader,
            child: wideLayout
                ? Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: switch (title) {
                          '设置' || '桌面歌词设置' || '音源与音质' || '数据管理' || '关于' => 840,
                          _ => 1200,
                        },
                      ),
                      child: content(),
                    ),
                  )
                : content(),
          ),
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
      await openPage(
        '桌面歌词设置',
        () => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Card(child: DesktopLyricsSettings(lyrics: lyrics)),
        ),
        showPlayer: false,
      );
    } finally {
      _desktopLyricsSettingsOpen = false;
    }
  }

  void openSearch() {
    final device = ref.read(deviceInfoProvider);
    if (device.isPad || device.isPc) {
      setState(() => showingSearch = true);
    } else {
      openPage('搜索音乐', searchPage, showAppBar: false, slideUp: true);
    }
  }

  void closeSearch() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => showingSearch = false);
  }

  Widget searchEntry({bool showAppLogo = false}) => MusicSearchBar(
    providers: music.searchProviders,
    selectedProvider: music.selectedProvider,
    onPlatformSelected: music.selectProvider,
    onTap: showAppLogo ? null : openSearch,
    showAppLogo: showAppLogo,
    hintText: showAppLogo ? '音乐，让每一刻更动听' : '搜索歌曲或歌手',
  );

  Widget recommendPage(bool sideNavigation) => Recommendations(
    music: music,
    leftPadding: sideNavigation ? 12 : 24,
    wideLayout: sideNavigation,
    searchBar: searchEntry(showAppLogo: music.selectedSource == null),
  );

  Widget playlistPage(bool sideNavigation) => LayoutBuilder(
    builder: (context, constraints) => CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            sideNavigation ? 12 : 24,
            16,
            sideNavigation
                ? (constraints.maxWidth - 1212).clamp(24, double.infinity)
                : 24,
            32,
          ),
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
          padding: EdgeInsets.fromLTRB(
            sideNavigation ? 12 : 24,
            16,
            sideNavigation
                ? (constraints.maxWidth - 1212).clamp(24, double.infinity)
                : 24,
            32,
          ),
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
                      ? 2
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
        onPressed: importSource,
        icon: const Icon(Icons.add_rounded),
        label: const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Text('导入本地音源'),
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
                                    child: Text(
                                      getQualityDisplayName(
                                        value,
                                        platformId: provider.id,
                                      ),
                                    ),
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
                                      getQualityDisplayName(
                                        music.qualityForPlatform(
                                          source,
                                          provider,
                                        ),
                                        platformId: provider.id,
                                      ),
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
  Widget settingsPage() => ListenableBuilder(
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
        if (DesktopLyricsScope.maybeOf(context) case final lyrics?) ...[
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.lyrics_outlined),
              title: const Text('桌面歌词设置'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openDesktopLyricsSettings(lyrics),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.graphic_eq_rounded),
            title: const Text('音源与音质'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage('音源与音质', sourcePage, showPlayer: false),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: const Text('数据管理'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage(
              '数据管理',
              () => DataManagementPage(
                music: music,
                themeController: widget.themeController,
              ),
              showPlayer: false,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('清空音乐缓存'),
            trailing: clearingAudioCache
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline_rounded),
            onTap: clearingAudioCache ? null : clearAudioCache,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('关于 RengarMusic'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage('关于', aboutPage, showPlayer: false),
          ),
        ),
      ],
    ),
  );

  Widget aboutPage() {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      children: [
        Center(
          child: CircleAvatar(
            radius: 36,
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            child: const Icon(Icons.music_note_rounded, size: 36),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'RengarMusic',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          '一款音乐管理与播放工具',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 32),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('在这里管理音乐、歌单和音源，享受属于你的聆听时光。'),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(
          onPressed: null,
          icon: const Icon(Icons.system_update_alt_rounded),
          label: const Text('版本更新'),
        ),
        const SizedBox(height: 8),
        Text(
          '版本更新暂未开放',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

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

class MusicSidebarNavigation extends StatelessWidget {
  const MusicSidebarNavigation({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.themeController,
    required this.onSearch,
    required this.onSettings,
    required this.extended,
    required this.width,
    required this.indicatorExtension,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final AppThemeController themeController;
  final VoidCallback onSearch;
  final VoidCallback onSettings;
  final bool extended;
  final double width;
  final double indicatorExtension;

  double get iconSize => extended ? 24 : 20;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = (indicatorExtension / 80).clamp(0.0, 1.0).toDouble();
    const destinations = [
      (
        label: '发现',
        icon: Icons.explore_outlined,
        selectedIcon: Icons.explore_rounded,
      ),
      (
        label: '歌单',
        icon: Icons.library_music_outlined,
        selectedIcon: Icons.library_music_rounded,
      ),
      (
        label: '我的',
        icon: Icons.person_outline_rounded,
        selectedIcon: Icons.person_rounded,
      ),
    ];
    final actions = [
      (label: '搜索', icon: Icons.search_rounded, onTap: onSearch),
      (label: '设置', icon: Icons.settings_outlined, onTap: onSettings),
    ];

    return SizedBox(
      width: width,
      height: double.infinity,
      child: Material(
        color: scheme.surface,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              SizedBox(
                width: width,
                height: 76,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 144,
                    maxWidth: 144,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 4, 22),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: Center(
                              child: AnimatedContainer(
                                duration: kThemeAnimationDuration,
                                curve: Curves.easeInOut,
                                width: extended ? 40 : 28,
                                height: extended ? 40 : 28,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(7),
                                  child: Image.asset(
                                    'assets/app_icon.png',
                                    excludeFromSemantics: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 0),
                          Expanded(
                            child: ExcludeSemantics(
                              excluding: !extended,
                              child: AnimatedSwitcher(
                                duration: kThemeAnimationDuration,
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: SlideTransition(
                                        position: Tween<Offset>(
                                          begin: const Offset(-.2, 0),
                                          end: Offset.zero,
                                        ).animate(animation),
                                        child: child,
                                      ),
                                    ),
                                child: extended
                                    ? Text(
                                        'Rengar\nMusic',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        key: const ValueKey('sidebar_brand'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                            ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var index = 0; index < destinations.length; index++)
                        Tooltip(
                          message: extended ? '' : destinations[index].label,
                          child: _SidebarDestinationButton(
                            width: width,
                            progress: progress,
                            iconSize: iconSize,
                            label: destinations[index].label,
                            icon: destinations[index].icon,
                            selectedIcon: destinations[index].selectedIcon,
                            selected: selectedIndex == index,
                            indicatorExtension: indicatorExtension,
                            onTap: () => onDestinationSelected(index),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (constraints.maxHeight - 76).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      children: [
                        ListenableBuilder(
                          listenable: themeController,
                          builder: (context, _) {
                            final index = _themeModeOptions.indexWhere(
                              (option) => option.mode == themeController.mode,
                            );
                            final option = _themeModeOptions[index];
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Tooltip(
                                message: option.label,
                                positionDelegate: _sidebarTooltipPosition,
                                child: _SidebarDestinationButton(
                                  width: 56,
                                  progress: 0,
                                  showLabel: false,
                                  iconSize: iconSize,
                                  label: option.label,
                                  icon: option.icon,
                                  selectedIcon: option.icon,
                                  selected: false,
                                  indicatorExtension: 0,
                                  onTap: () => themeController.selectMode(
                                    _themeModeOptions[(index + 1) %
                                            _themeModeOptions.length]
                                        .mode,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        for (final action in actions)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Tooltip(
                              message: action.label,
                              positionDelegate: _sidebarTooltipPosition,
                              child: _SidebarDestinationButton(
                                width: 56,
                                progress: 0,
                                showLabel: false,
                                iconSize: iconSize,
                                label: action.label,
                                icon: action.icon,
                                selectedIcon: action.icon,
                                selected: false,
                                indicatorExtension: 0,
                                onTap: action.onTap,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarDestinationButton extends StatelessWidget {
  const _SidebarDestinationButton({
    required this.width,
    required this.progress,
    this.showLabel = true,
    required this.iconSize,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.indicatorExtension,
    required this.onTap,
  });

  final double width;
  final double progress;
  final bool showLabel;
  final double iconSize;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final double indicatorExtension;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.labelMedium;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          customBorder: _SidebarHoverBorder(
            rightInset: width - (56 + indicatorExtension),
          ),
          hoverColor: scheme.primary.withValues(alpha: .08),
          splashColor: scheme.primary.withValues(alpha: .12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SizedBox(
              width: width,
              height: 36,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 2,
                    width: 56 + indicatorExtension,
                    height: 32,
                    child: AnimatedContainer(
                      duration: kThemeAnimationDuration,
                      curve: Curves.easeInOut,
                      decoration: BoxDecoration(
                        color: selected ? scheme.secondaryContainer : null,
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: Center(
                          child: Icon(
                            selected ? selectedIcon : icon,
                            size: iconSize,
                            color: selected
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (showLabel)
                        Expanded(
                          child: ClipRect(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Opacity(
                                opacity: progress,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textStyle?.copyWith(
                                    fontSize: (textStyle.fontSize ?? 12) + 2,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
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

/// Makes the hover tint match the selection indicator's size.
class _SidebarHoverBorder extends ShapeBorder {
  const _SidebarHoverBorder({required this.rightInset});

  final double rightInset;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            rect.left,
            rect.top + 8,
            rect.right - rightInset,
            rect.bottom - 8,
          ),
          const Radius.circular(16),
        ),
      );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) =>
      _SidebarHoverBorder(rightInset: rightInset * t);
}
