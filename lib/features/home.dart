import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:rengar_music/features/search_page.dart';

class MusicHome extends StatefulWidget {
  const MusicHome({
    super.key,
    required this.controller,
    required this.themeController,
  });
  final MusicController controller;
  final AppThemeController themeController;
  @override
  State<MusicHome> createState() => _MusicHomeState();
}

class _MusicHomeState extends State<MusicHome> {
  int tab = 0;
  final search = TextEditingController();
  MusicController get music => widget.controller;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> importSource() async {
    try {
      await music.importSource();
    } on FormatException catch (error) {
      message(error.message);
    } catch (_) {
      message('导入失败，请选择有效的音源文件');
    }
  }

  Future<void> play(Song song) => music.play(song, songs: music.results);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: music,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      return Scaffold(
        body: SafeArea(
          child: IndexedStack(
            index: tab,
            children: [recommendPage(), playlistPage(), profilePage()],
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MusicMiniPlayer(music: music),
            NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (value) => setState(() => tab = value),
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
      );
    },
  );
  void openPage(
    String title,
    Widget Function() content, {
    bool showAppBar = true,
    bool slideUp = false,
    bool showPlayer = true,
  }) {
    Widget buildPage(BuildContext routeContext) => ListenableBuilder(
      listenable: music,
      builder: (routeContext, _) => MusicPageScaffold(
        music: music,
        showPlayer: showPlayer,
        appBar: showAppBar ? AppBar(title: Text(title)) : null,
        body: SafeArea(child: content()),
      ),
    );

    Navigator.of(context).push(
      slideUp
          ? PageRouteBuilder<void>(
              pageBuilder: (context, animation, secondaryAnimation) =>
                  buildPage(context),
              transitionDuration: const Duration(milliseconds: 300),
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder:
                  (context, animation, secondaryAnimation, child) =>
                      SlideTransition(
                        position:
                            Tween<Offset>(
                              begin: const Offset(0, .05),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeOutCubic,
                              ),
                            ),
                        child: child,
                      ),
            )
          : MaterialPageRoute<void>(builder: buildPage),
    );
  }

  void openSearch() =>
      openPage('搜索音乐', searchPage, showAppBar: false, slideUp: true);

  Widget searchEntry() => MusicSearchBar(
    providers: music.searchProviders,
    selectedProvider: music.selectedProvider,
    onPlatformSelected: music.selectProvider,
    onTap: openSearch,
  );

  Widget recommendPage() => Recommendations(
    music: music,
    searchBar: searchEntry(),
    openSources: () => openPage('音源管理', sourcePage),
  );

  Widget playlistPage() => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        sliver: SliverList.list(
          children: [
            searchEntry(),
            const SizedBox(height: 30),
            LocalPlaylists(music: music),
          ],
        ),
      ),
    ],
  );

  Widget profilePage() => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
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
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.history_rounded)),
                title: const Text('最近播放'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  music.loadRecentPlays();
                  openPage('最近播放', recentPlaysPage);
                },
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget recentPlaysPage() {
    final songs = music.recentPlays;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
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
        else
          ...songs.map(
            (song) => QueueSongTile(
              music: music,
              song: song,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 52,
                  height: 52,
                  child: Artwork(url: song.cover, radius: 9),
                ),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    song.artist,
                    song.album,
                  ].where((value) => value.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget page({
    required String eyebrow,
    required String title,
    required String subtitle,
    required Widget child,
  }) => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
        sliver: SliverList.list(
          children: [
            Text(
              eyebrow,
              style: TextStyle(
                letterSpacing: 2.4,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 30),
            child,
          ],
        ),
      ),
    ],
  );
  Widget searchPage() => MusicSearchPage(
    music: music,
    controller: search,
    openSources: () => openPage('音源管理', sourcePage),
  );
  Widget sourcePage() => page(
    eyebrow: 'YOUR SOURCES',
    title: '音源管理',
    subtitle: '你的音源，由你掌控。',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: importSource,
          icon: const Icon(Icons.add_rounded),
          label: const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text('导入本地音源'),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '支持澜音 Ceru v3 插件。搜索与播放由插件提供。',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 24),
        if (music.sources.isEmpty)
          empty(Icons.library_music_outlined, '还没有音源', '选择设备中的 .js 文件，添加你的音源。')
        else
          ...music.sources.map(
            (source) => Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.graphic_eq_rounded),
                ),
                title: Text(source.name),
                subtitle: Text(
                  [
                    if (source.version.isNotEmpty) source.version,
                    if (source.author.isNotEmpty) source.author,
                    if (source.providers.isNotEmpty) source.providers.join('、'),
                    if (source.pluginId.isEmpty) '旧格式，不受支持' else '可用于搜索',
                  ].join(' · '),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: '删除音源',
                  onPressed: () async {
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
                    if (confirmed == true) {
                      await music.removeSource(source);
                    }
                  },
                ),
              ),
            ),
          ),
      ],
    ),
  );
  Widget settingsPage() => ListenableBuilder(
    listenable: widget.themeController,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Card(
          child: ListTile(
            title: const Text('外观'),
            trailing: DropdownButtonHideUnderline(
              child: DropdownButton<ThemeMode>(
                key: const ValueKey('theme_mode_dropdown'),
                value: widget.themeController.mode,
                items: const [
                  DropdownMenuItem(
                    value: ThemeMode.system,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.brightness_auto_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('跟随系统'),
                      ],
                    ),
                  ),
                  DropdownMenuItem(
                    value: ThemeMode.light,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.light_mode_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('浅色模式'),
                      ],
                    ),
                  ),
                  DropdownMenuItem(
                    value: ThemeMode.dark,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.dark_mode_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('深色模式'),
                      ],
                    ),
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
            title: const Text('主题色'),
            trailing: DropdownButtonHideUnderline(
              child: DropdownButton<AppThemeColor>(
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
                  if (color != null) widget.themeController.select(color);
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.graphic_eq_rounded),
            title: const Text('音源管理'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage('音源管理', sourcePage, showPlayer: false),
          ),
        ),
        const SizedBox(height: 8),
        const Card(
          child: ListTile(
            leading: Icon(Icons.favorite_border_rounded),
            title: Text('Rengar Music'),
          ),
        ),
      ],
    ),
  );
  Widget empty(
    IconData icon,
    String title,
    String detail, {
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
        const SizedBox(height: 8),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        if (action != null)
          TextButton(onPressed: action, child: Text(actionLabel!)),
      ],
    ),
  );
}
