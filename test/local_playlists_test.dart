import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const song = Song(
  id: 'track',
  title: '测试歌曲',
  artist: '歌手',
  source: 'provider',
  sourceId: 'plugin',
  album: '专辑',
  duration: Duration(seconds: 123),
  raw: {
    'ref': {'id': 'track', 'providerId': 'provider'},
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('歌单持久化、歌曲去重及喜欢歌单保护', () async {
    final music = MusicController();
    await music.initialize();
    music.sources = [
      const MusicSource(
        id: 'plugin',
        name: '插件',
        version: '',
        author: '',
        pluginId: 'stable-plugin',
      ),
    ];
    expect(music.localPlaylists.single.name, '我喜欢的音乐');
    await music.renameLocalPlaylist(LocalPlaylist.favoritesId, '不能改名');
    await music.deleteLocalPlaylist(LocalPlaylist.favoritesId);
    await music.createLocalPlaylist('  夜晚  ');
    final id = music.localPlaylists.last.id;
    await music.addSongToPlaylist(id, song);
    await music.addSongToPlaylist(id, song);
    await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);
    await music.renameLocalPlaylist(id, '夜色');
    expect(music.localPlaylists.last.songs, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    final json = jsonDecode(prefs.getString('local_library')!) as Map;
    expect(json['version'], 1);
    final restored = MusicController();
    await restored.initialize();
    expect(restored.localPlaylists.map((item) => item.name), ['我喜欢的音乐', '夜色']);
    expect(restored.localPlaylists.last.songs.single.raw['ref']['id'], 'track');
    expect(restored.localPlaylists.last.songs.single.sourceId, 'plugin');
    expect(
      restored.localPlaylists.last.songs.single.sourcePluginId,
      'stable-plugin',
    );
    expect(
      restored.localPlaylists.last.songs.single.duration,
      const Duration(seconds: 123),
    );
    expect(restored.isFavorite(song), isTrue);
    await restored.removeSongFromPlaylist(LocalPlaylist.favoritesId, song);
    await restored.deleteLocalPlaylist(id);
    expect(restored.localPlaylists.single.songs, isEmpty);
    music.dispose();
    restored.dispose();
  });

  test('排序操作持久化并保留喜欢歌单及歌曲状态', () async {
    final music = MusicController();
    await music.initialize();
    await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);
    await music.createLocalPlaylist('第一');
    final first = music.localPlaylists.last.id;
    await music.createLocalPlaylist('第二');
    final second = music.localPlaylists.last.id;
    await music.moveLocalPlaylist(second, PlaylistMove.first);
    expect(music.localPlaylists.map((item) => item.name), [
      '第二',
      '我喜欢的音乐',
      '第一',
    ]);
    await music.moveLocalPlaylist(second, PlaylistMove.down);
    expect(music.localPlaylists.map((item) => item.name), [
      '我喜欢的音乐',
      '第二',
      '第一',
    ]);
    await music.moveLocalPlaylist(first, PlaylistMove.up);
    expect(music.localPlaylists.map((item) => item.name), [
      '我喜欢的音乐',
      '第一',
      '第二',
    ]);
    await music.moveLocalPlaylist(LocalPlaylist.favoritesId, PlaylistMove.last);
    await music.moveLocalPlaylist(LocalPlaylist.favoritesId, PlaylistMove.down);
    expect(music.isFavorite(song), isTrue);
    final restored = MusicController();
    await restored.initialize();
    expect(restored.localPlaylists.map((item) => item.name), [
      '第一',
      '第二',
      '我喜欢的音乐',
    ]);
    expect(restored.isFavorite(song), isTrue);
    await restored.deleteLocalPlaylist(LocalPlaylist.favoritesId);
    expect(restored.localPlaylists, hasLength(3));
    music.dispose();
    restored.dispose();
  });

  testWidgets('长按显示带图标的操作，并可调整排序', (tester) async {
    final music = MusicController();
    await music.initialize();
    await music.createLocalPlaylist('测试歌单');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicControllerOverrideProvider.overrideWithValue(music)],
        child: MaterialApp(
          home: MusicHome(themeController: AppThemeController()),
        ),
      ),
    );
    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    final playlistRect = tester.getRect(find.text('测试歌单'));
    await tester.longPress(find.text('测试歌单'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      findsNWidgets(6),
    );
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      tester.getTopLeft(find.text('置顶')).dy,
      greaterThan(playlistRect.top),
    );
    expect(find.text('置顶'), findsOneWidget);
    expect(find.text('上移'), findsOneWidget);
    expect(find.text('下移'), findsOneWidget);
    expect(find.text('移到最后'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('删除歌单'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byIcon(Icons.vertical_align_top_rounded), findsOneWidget);
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(music.localPlaylists.first.name, '测试歌单');
    await tester.longPress(find.text('我喜欢的音乐'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsNothing);
    expect(find.text('删除歌单'), findsNothing);
    expect(find.text('上移'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  test('未知版本的数据不会被覆盖', () async {
    const futureLibrary = '{"version":2,"playlists":[]}';
    SharedPreferences.setMockInitialValues({'local_library': futureLibrary});
    final music = MusicController();
    await music.initialize();
    await expectLater(music.createLocalPlaylist('新歌单'), throwsFormatException);
    expect(
      (await SharedPreferences.getInstance()).getString('local_library'),
      futureLibrary,
    );
    music.dispose();
  });

  testWidgets('歌单页面支持创建、编辑和删除，喜欢歌单没有操作菜单', (tester) async {
    final music = MusicController();
    await music.initialize();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicControllerOverrideProvider.overrideWithValue(music)],
        child: MaterialApp(
          home: MusicHome(themeController: AppThemeController()),
        ),
      ),
    );
    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.byTooltip('歌单操作'), findsNothing);
    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '旅行');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('旅行'), findsOneWidget);
    await tester.tap(find.byTooltip('歌单操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '旅行途中');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('旅行途中'), findsOneWidget);
    await tester.tap(find.byTooltip('歌单操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('旅行途中'), findsNothing);
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });
}
