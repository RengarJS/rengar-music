import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/recommendations.dart';

class MusicHome extends StatefulWidget {
  const MusicHome({super.key, required this.controller});
  final MusicController controller;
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

  Future<void> runSearch(String text) async {
    if (text.trim().isEmpty) return;
    await music.search(text);
  }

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
            if (music.current != null) miniPlayer(),
            NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (value) => setState(() => tab = value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.explore_outlined),
                  selectedIcon: Icon(Icons.explore_rounded),
                  label: '推荐',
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
  void openPage(String title, Widget Function() content) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => ListenableBuilder(
          listenable: music,
          builder: (routeContext, _) => Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SafeArea(child: content()),
            bottomNavigationBar: music.current == null
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: miniPlayer(),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  void openSearch() => openPage('搜索', searchPage);

  void submitHomeSearch(String value) {
    if (value.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    openSearch();
    runSearch(value);
  }

  Widget platformIcon(String? id, {double size = 22}) {
    final asset = switch (id) {
      'tx' ||
      'wy' ||
      'kg' ||
      'kw' ||
      'mg' ||
      'qs' => 'assets/platform_icons/$id.png',
      _ => null,
    };
    return SizedBox.square(
      dimension: size + 8,
      child: Center(
        child: asset == null
            ? Icon(
                Icons.graphic_eq_rounded,
                size: size,
                color: Theme.of(context).colorScheme.primary,
              )
            : Image.asset(
                asset,
                width: size,
                height: size,
                excludeFromSemantics: true,
              ),
      ),
    );
  }

  Widget platformOption(CeruProvider provider) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      platformIcon(provider.id),
      const SizedBox(width: 10),
      Flexible(child: Text(provider.name, overflow: TextOverflow.ellipsis)),
    ],
  );

  Widget searchEntry() {
    final scheme = Theme.of(context).colorScheme;
    final selected = music.searchProviders
        .where((provider) => provider.id == music.selectedProvider)
        .firstOrNull;
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          PopupMenuButton<String>(
            tooltip: selected == null ? '暂无搜索平台，请先导入音源' : '切换搜索平台',
            enabled: music.searchProviders.isNotEmpty,
            initialValue: selected?.id,
            onSelected: music.selectProvider,
            itemBuilder: (_) => music.searchProviders
                .map(
                  (provider) => PopupMenuItem(
                    value: provider.id,
                    child: platformOption(provider),
                  ),
                )
                .toList(),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 5),
              child: Row(
                children: [
                  platformIcon(selected?.id),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 22, color: scheme.outlineVariant),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: search,
              textInputAction: TextInputAction.search,
              onSubmitted: submitHomeSearch,
              decoration: const InputDecoration(
                hintText: '搜索歌曲或歌手',
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          IconButton(
            tooltip: '搜索',
            onPressed: () => submitHomeSearch(search.text),
            icon: Icon(Icons.search_rounded, color: scheme.primary),
          ),
        ],
      ),
    );
  }

  Widget mainPage({
    required String eyebrow,
    required String title,
    required String subtitle,
    required Widget child,
    bool showSettings = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          sliver: SliverList.list(
            children: [
              if (showSettings)
                Row(
                  children: [
                    Expanded(child: searchEntry()),
                    const SizedBox(width: 10),
                    IconButton(
                      tooltip: '设置',
                      onPressed: () => openPage('设置', settingsPage),
                      icon: const Icon(Icons.settings_outlined),
                      style: IconButton.styleFrom(
                        backgroundColor: scheme.surfaceContainerHighest
                            .withValues(alpha: .55),
                        minimumSize: const Size(54, 54),
                      ),
                    ),
                  ],
                )
              else
                searchEntry(),
              const SizedBox(height: 36),
              Text(
                eyebrow,
                style: TextStyle(
                  letterSpacing: 2.4,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 7),
              Text(subtitle, style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 30),
              child,
            ],
          ),
        ),
      ],
    );
  }

  Widget recommendPage() => Recommendations(
    music: music,
    searchBar: searchEntry(),
    openSources: () => openPage('音源管理', sourcePage),
  );

  Widget playlistPage() => mainPage(
    eyebrow: 'YOUR LIBRARY',
    title: '歌单',
    subtitle: '收藏喜欢的旋律，留住每一刻心情。',
    child: empty(Icons.queue_music_rounded, '歌单功能正在准备中', '以后可以在这里整理你喜欢的音乐。'),
  );

  Widget profilePage() => mainPage(
    eyebrow: 'YOUR MUSIC',
    title: '我的',
    subtitle: '你的音乐空间，由你做主。',
    showSettings: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '音乐工具',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: const CircleAvatar(child: Icon(Icons.graphic_eq_rounded)),
            title: const Text('音源管理'),
            subtitle: const Text('导入和管理你的音乐音源'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage('音源管理', sourcePage),
          ),
        ),
      ],
    ),
  );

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
  Widget searchPage() => page(
    eyebrow: 'SEARCH',
    title: '搜索音乐',
    subtitle: '找到你想听的声音。',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          onSubmitted: runSearch,
          decoration: InputDecoration(
            hintText: '搜索歌曲或歌手',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(
              onPressed: () => runSearch(search.text),
              icon: const Icon(Icons.arrow_forward_rounded),
            ),
            filled: true,
            fillColor: Theme.of(context).colorScheme.surfaceContainerHighest
                .withValues(alpha: .5),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (music.searchProviders.isNotEmpty) ...[
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: music.selectedProvider,
            decoration: const InputDecoration(
              labelText: '搜索平台',
              border: OutlineInputBorder(),
            ),
            items: music.searchProviders
                .map(
                  (provider) => DropdownMenuItem(
                    value: provider.id,
                    child: platformOption(provider),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) music.selectProvider(value);
            },
          ),
        ],
        const SizedBox(height: 28),
        if (music.playbackError != null) ...[
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.error_outline_rounded),
              title: Text(music.playbackError!),
              trailing:
                  music.failedQueueIndex >= 0 && music.resolvingSong == null
                  ? TextButton(
                      onPressed: () =>
                          music.playQueueIndex(music.failedQueueIndex),
                      child: const Text('重试'),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (music.searching)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (music.error != null)
          empty(
            Icons.cloud_off_outlined,
            music.error!,
            music.sources.isEmpty ? '请先导入可搜索的澜音插件。' : '请检查网络后重试，或选择其他平台。',
            action: music.sources.isEmpty
                ? () => openPage('音源管理', sourcePage)
                : null,
            actionLabel: '前往音源',
          )
        else if (music.results.isEmpty)
          empty(
            Icons.multitrack_audio_rounded,
            '从一首歌开始',
            music.sources.isEmpty
                ? '先导入澜音插件，再寻找你喜欢的音乐。'
                : music.hasSearched
                ? '没有找到匹配的歌曲，请尝试其他关键词。'
                : '输入歌曲名或歌手，开始搜索。',
          )
        else ...[
          const Text(
            '搜索结果',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          ...music.results.map(
            (song) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: cover(song, 52),
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${song.artist} · ${song.source}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: identical(music.resolvingSong, song)
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_circle_outline_rounded),
              onTap: () => play(song),
            ),
          ),
        ],
      ],
    ),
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
  Widget settingsPage() => page(
    eyebrow: 'PREFERENCES',
    title: '设置',
    subtitle: '为你调整恰到好处的聆听体验。',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '关于',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.favorite_border_rounded),
            title: Text('Rengar Music'),
            subtitle: Text('iOS 首版开发中'),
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
  Widget cover(Song song, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(13),
    child: Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.primaryContainer,
      child: song.cover == null
          ? const Icon(Icons.music_note_rounded)
          : Image.network(
              song.cover!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Icon(Icons.music_note_rounded),
            ),
    ),
  );
  Widget miniPlayer() => InkWell(
    onTap: () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ListenableBuilder(
        listenable: music,
        builder: (_, _) => playerSheet(),
      ),
    ),
    child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          cover(music.current!, 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  music.current!.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  music.current!.artist,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          StreamBuilder<PlayerState>(
            stream: music.player.playerStateStream,
            builder: (_, snapshot) => IconButton(
              onPressed: music.togglePlayback,
              icon: Icon(
                snapshot.data?.playing == true &&
                        snapshot.data?.processingState !=
                            ProcessingState.completed
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Widget playerSheet() => SafeArea(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 20, 30, 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            cover(music.current!, 220),
            const SizedBox(height: 25),
            Text(
              music.current!.title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(music.current!.artist),
            const SizedBox(height: 24),
            StreamBuilder<Duration>(
              stream: music.player.positionStream,
              builder: (_, snapshot) {
                final duration = music.player.duration ?? Duration.zero;
                final position = snapshot.data ?? Duration.zero;
                return Slider(
                  value: position.inMilliseconds.toDouble().clamp(
                    0,
                    duration.inMilliseconds.toDouble(),
                  ),
                  max: duration.inMilliseconds > 0
                      ? duration.inMilliseconds.toDouble()
                      : 1,
                  onChanged: (value) =>
                      music.player.seek(Duration(milliseconds: value.round())),
                );
              },
            ),
            if (music.playbackError != null) ...[
              Text(
                music.playbackError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: () => music.playQueueIndex(music.failedQueueIndex),
                child: const Text('重试'),
              ),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: '上一首',
                  onPressed: music.queueIndex > 0 && music.resolvingSong == null
                      ? () => music.playQueueIndex(music.queueIndex - 1)
                      : null,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                const SizedBox(width: 20),
                StreamBuilder<PlayerState>(
                  stream: music.player.playerStateStream,
                  builder: (_, snapshot) => IconButton.filled(
                    iconSize: 38,
                    onPressed: music.togglePlayback,
                    icon: Icon(
                      snapshot.data?.playing == true &&
                              snapshot.data?.processingState !=
                                  ProcessingState.completed
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                IconButton(
                  tooltip: '下一首',
                  onPressed:
                      music.queueIndex >= 0 &&
                          music.queueIndex < music.queue.length - 1 &&
                          music.resolvingSong == null
                      ? () => music.playQueueIndex(music.queueIndex + 1)
                      : null,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
            if (music.resolvingSong != null) ...[
              const SizedBox(height: 12),
              const Text('正在获取播放地址…'),
            ],
          ],
        ),
      ),
    ),
  );
}
