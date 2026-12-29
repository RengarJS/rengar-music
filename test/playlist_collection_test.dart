import 'package:rengar_music/core/plugin_runtime.dart';

import 'dart:io';

import 'package:rengar_music/core/local_audio.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/playlist_picker.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

extension on WidgetTester {
  Future<void> pumpApp(Widget widget) =>
      pumpWidget(ProviderScope(child: widget));
}

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _Music extends MusicController {
  _Music({super.storage}) : super(player: _Player());

  final pages = <String?, (List<Song>, String?)>{};
  final requests = <String?>[];

  @override
  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    PluginCancellationToken? cancellationToken,
    String? cursor,
  }) async {
    requests.add(cursor);
    final page = pages[cursor];
    if (page == null) throw StateError('page failed');
    return page;
  }
}

class _FailingStorage extends MusicStorage {
  @override
  Future<void> saveLibrary(String value) async =>
      throw StateError('save failed');
}

const _first = Song(id: '1', title: 'One', artist: 'A', source: 'test');
const _second = Song(id: '2', title: 'Two', artist: 'B', source: 'test');

PlaylistEntry _playlist() => PlaylistEntry.fromPlugin({
  'title': '远程歌单',
  'provider': 'test',
  'id': '42',
}, 'source');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> expectUnchangedOnHover(
    WidgetTester tester,
    Finder boundaryFinder,
    Finder target,
  ) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(boundaryFinder);
    final before = boundary.toImageSync();
    addTearDown(before.dispose);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(target));
    await tester.pumpAndSettle();
    await expectLater(boundaryFinder, matchesReferenceImage(before));
    await mouse.removePointer();
  }

  for (final brightness in Brightness.values) {
    testWidgets('歌曲行在 $brightness 鼠标悬停时保持原色', (tester) async {
      final music = _Music()..pages[null] = ([_first, _second], null);
      addTearDown(music.dispose);
      final key = GlobalKey();
      await tester.pumpApp(
        MaterialApp(
          theme: buildAppTheme(AppThemeColor.lavender, brightness),
          home: RepaintBoundary(
            key: key,
            child: PlaylistDetail(music: music, playlist: _playlist()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectUnchangedOnHover(
        tester,
        find.byKey(key),
        find.byType(QueueSongTile).first,
      );
    });

    testWidgets('歌单卡片在 $brightness 鼠标悬停时保持原色', (tester) async {
      final key = GlobalKey();
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(AppThemeColor.lavender, brightness),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  height: 232,
                  child: PlaylistCard(
                    width: 152,
                    playlist: _playlist(),
                    heroTag: 'cover',
                    cover: const ColoredBox(color: Colors.blue),
                    onTap: () => opened = true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final card = find.byKey(key);
      await expectUnchangedOnHover(tester, card, card);
      await tester.tap(card);
      expect(opened, isTrue);
    });
  }

  test('旧歌单补齐本地歌曲，导入去重且重启后保留', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    AudioInput input(String name, int byte) => (
      name: name,
      copy: (file) async {
        await file.writeAsBytes([byte]);
      },
    );
    final result = await importAudio(
      Stream.fromIterable([
        input('歌曲.MP3', 1),
        input('副本.mp3', 1),
        input('歌曲.MP3', 2),
        input('封面.jpg', 3),
        (
          name: '错误.wav',
          copy: (File file) async => throw const FileSystemException(),
        ),
      ]),
      dir,
    );
    expect(result.failed, 1);
    expect(await dir.list().length, 2);
    final music = _Music();
    addTearDown(music.dispose);
    await music.storage.saveLibrary(
      encodeLocalLibrary([LocalPlaylist.favorites]),
    );
    expect(await music.addLocalAudio(result.songs), 2);
    expect(await music.addLocalAudio(result.songs), 0);
    await music.deleteLocalPlaylist(LocalPlaylist.localId);
    await music.renameLocalPlaylist(LocalPlaylist.localId, '改名');
    await music.reloadBackupData();
    final playlist = music.localPlaylists.singleWhere((item) => item.isLocal);
    expect(playlist.name, '本地歌曲');
    expect(playlist.songs.map((song) => song.title), ['歌曲', '歌曲']);
    await expectLater(importedFile('../secret.mp3'), throwsFormatException);
  });

  testWidgets('本地歌曲详情提供文件多选和目录导入', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(body: LocalPlaylists(music: music)),
      ),
    );
    await tester.tap(find.text('本地歌曲'));
    await tester.pumpAndSettle();
    expect(find.text('选择歌曲'), findsOneWidget);
    expect(find.text('选择文件夹'), findsOneWidget);
  });

  test('收藏保存歌单信息，可重命名并随备份恢复，但不能编辑歌曲', () async {
    final music = _Music()
      ..pages[null] = ([_first], 'next')
      ..pages['next'] = ([_first, _second], null);
    addTearDown(music.dispose);
    final playlist = _playlist();

    final id = await music.collectPlaylist(playlist);
    expect(music.requests, isEmpty);
    expect(music.collectedPlaylist(playlist)!.songs, isEmpty);
    expect((await music.storage.readLibrary())!, isNot(contains('One')));
    await music.renameLocalPlaylist(id, '我的歌单');
    await expectLater(
      music.removeSongFromPlaylist(id, _first),
      throwsFormatException,
    );
    await expectLater(
      music.addSongToPlaylist(id, _second),
      throwsFormatException,
    );
    expect((await music.storage.readLibrary())!, isNot(contains('One')));
    expect(await music.collectPlaylist(playlist), id);
    expect(music.requests, isEmpty);
    expect(music.collectedPlaylist(playlist)!.name, '我的歌单');

    final backup = DataBackup(music.storage);
    final exported = await backup.export();
    SharedPreferences.setMockInitialValues({});
    final restoredStorage = MusicStorage();
    final restoredBackup = DataBackup(restoredStorage);
    await restoredBackup.restore(restoredBackup.parse(exported));
    final restored = _Music(storage: restoredStorage);
    addTearDown(restored.dispose);
    await restored.reloadBackupData();
    expect(restored.collectedPlaylist(playlist)!.name, '我的歌单');
    await expectLater(
      restored.addSongToPlaylist(id, _first),
      throwsFormatException,
    );
    final localId = await restored.createLocalPlaylistAndGetId('自建歌单');
    await restored.addSongToPlaylist(localId, _first);
    expect(
      restored.localPlaylists
          .firstWhere((item) => item.id == localId)
          .songs
          .length,
      1,
    );
    await restored.removeSongFromPlaylist(localId, _first);
    expect(
      restored.localPlaylists.firstWhere((item) => item.id == localId).songs,
      isEmpty,
    );
    await restored.deleteLocalPlaylist(id);
    expect(restored.collectedPlaylist(playlist), isNull);
  });

  test('音源歌曲总数随收藏及备份保存，未知和零首歌曲正确区分', () async {
    final music = _Music();
    addTearDown(music.dispose);
    final playlist = PlaylistEntry.fromPlugin({
      'title': '带总数的歌单',
      'id': 'counted',
      'provider': 'test',
      'trackCount': 37,
    }, 'source');
    expect(_playlist().trackCount, isNull);
    expect(playlist.trackCount, 37);
    expect(playlist.withTrackCount(0).trackCount, 0);
    await music.collectPlaylist(playlist);
    await music.renameLocalPlaylist(
      music.collectedPlaylist(playlist)!.id,
      '重命名',
    );
    final backup = DataBackup(music.storage);
    final exported = await backup.export();
    SharedPreferences.setMockInitialValues({});
    final storage = MusicStorage();
    final restoredBackup = DataBackup(storage);
    await restoredBackup.restore(restoredBackup.parse(exported));
    final restored = _Music(storage: storage);
    addTearDown(restored.dispose);
    await restored.reloadBackupData();
    expect(
      restored.collectedPlaylist(playlist)!.remotePlaylist!.trackCount,
      37,
    );
    await restored.updateCollectedPlaylistTrackCount(playlist, 0);
    await restored.reloadBackupData();
    expect(restored.collectedPlaylist(playlist)!.remotePlaylist!.trackCount, 0);
  });

  testWidgets('歌单歌曲卡片留出行距和左右内边距', (tester) async {
    final music = _Music()..pages[null] = ([_first, _second], null);
    addTearDown(music.dispose);
    await tester.pumpApp(
      MaterialApp(
        home: PlaylistDetail(music: music, playlist: _playlist()),
      ),
    );
    await tester.pumpAndSettle();
    final rows = find.byType(QueueSongTile);
    final tiles = find.descendant(of: rows, matching: find.byType(ListTile));
    final first = tester.getRect(tiles.first);
    final row = tester.getRect(rows.first);
    expect(tester.getRect(tiles.last).top - first.bottom, 8);
    final cover = tester.getRect(
      find.descendant(of: tiles.first, matching: find.byType(Artwork)),
    );
    expect(first.left - row.left, cover.top - first.top);
    expect(row.right - first.right, first.bottom - cover.bottom);

    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpApp(
      MaterialApp(
        home: PlaylistDetail(
          music: music,
          playlist: _playlist(),
          wideLayout: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(rows.last).left - tester.getRect(rows.first).right,
      8,
    );
  });

  testWidgets('歌单列表显示已知总数，加载完整后更新未知总数', (tester) async {
    final music = _Music()..pages[null] = ([_first, _second], null);
    addTearDown(music.dispose);
    await music.collectPlaylist(_playlist());
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => LocalPlaylists(music: music),
          ),
        ),
      ),
    );
    expect(find.text('歌曲数量未知'), findsOneWidget);
    expect(music.requests, isEmpty);
    await tester.tap(find.text('远程歌单'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('One'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('2 首歌曲'), findsOneWidget);
    expect(music.collectedPlaylist(_playlist())!.remotePlaylist!.trackCount, 2);
  });

  testWidgets('还有后续分页时不会把当前页数量当作总数', (tester) async {
    final music = _Music()..pages[null] = ([_first], 'next');
    addTearDown(music.dispose);
    await tester.pumpApp(
      MaterialApp(
        home: PlaylistDetail(music: music, playlist: _playlist()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏歌单'));
    await tester.pumpAndSettle();
    expect(
      music.collectedPlaylist(_playlist())!.remotePlaylist!.trackCount,
      isNull,
    );
  });

  testWidgets('打开收藏歌单时请求歌曲，重新打开时获取最新数据', (tester) async {
    final music = _Music()..pages[null] = ([_first], null);
    addTearDown(music.dispose);
    final id = await music.collectPlaylist(_playlist());
    await music.renameLocalPlaylist(id, '重命名的收藏歌单');
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(body: LocalPlaylists(music: music)),
      ),
    );
    expect(music.requests, isEmpty);
    await tester.tap(find.text('重命名的收藏歌单'));
    await tester.pumpAndSettle();
    expect(music.requests, [null]);
    expect(find.byType(PlaylistDetail), findsOneWidget);
    expect(find.byType(LocalPlaylistDetail), findsNothing);
    expect(find.text('重命名的收藏歌单'), findsOneWidget);
    expect(
      tester.widget<QueueSongTile>(find.byType(QueueSongTile)).localPlaylistId,
      isNull,
    );
    expect(find.text('One'), findsOneWidget);
    Navigator.of(tester.element(find.text('One'))).pop();
    await tester.pumpAndSettle();
    music.pages[null] = ([_second], null);
    await tester.tap(find.text('重命名的收藏歌单'));
    await tester.pumpAndSettle();
    expect(music.requests, [null, null]);
    expect(find.text('Two'), findsOneWidget);
  });

  testWidgets('添加歌曲时只显示自建歌单', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await music.collectPlaylist(_playlist());
    await music.createLocalPlaylist('自建歌单');
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => choosePlaylistForSong(context, music, _first),
              child: const Text('选择歌单'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('选择歌单'));
    await tester.pumpAndSettle();
    expect(find.text('自建歌单'), findsOneWidget);
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.text('远程歌单'), findsNothing);
  });

  testWidgets('电脑上歌单卡片统一显示箭头，右键打开操作菜单', (tester) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = _Music();
    addTearDown(music.dispose);
    await music.createLocalPlaylist('自建歌单');
    await music.collectPlaylist(_playlist());
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) =>
                LocalPlaylists(music: music, wideLayout: true),
          ),
        ),
      ),
    );
    expect(find.byIcon(SolarIconsOutline.altArrowRight), findsNWidgets(4));
    expect(find.byIcon(SolarIconsOutline.menuDots), findsNothing);
    await tester.tapAt(
      tester.getCenter(find.text('远程歌单')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('删除歌单'), findsOneWidget);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '收藏改名');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('收藏改名'), findsOneWidget);
  });

  testWidgets('长按歌单显示菜单，我喜欢的音乐保留保护规则', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await music.createLocalPlaylist('自建歌单');
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(body: LocalPlaylists(music: music)),
      ),
    );
    await tester.longPress(find.text('自建歌单'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('删除歌单'), findsOneWidget);
    Navigator.of(tester.element(find.text('编辑'))).pop();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('我喜欢的音乐'));
    await tester.pumpAndSettle();
    expect(find.text('上移'), findsOneWidget);
    expect(find.text('编辑'), findsNothing);
    expect(find.text('删除歌单'), findsNothing);
  });

  testWidgets('收藏成功时在当前页面显示提示，不报告失败', (tester) async {
    final music = _Music()..pages[null] = ([_first], null);
    addTearDown(music.dispose);
    final errors = <String>[];
    final subscription = AppErrors.stream.listen(errors.add);
    addTearDown(subscription.cancel);
    await tester.pumpApp(
      MaterialApp(
        home: PlaylistDetail(music: music, playlist: _playlist()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏歌单'));
    await tester.pumpAndSettle();
    expect(music.collectedPlaylist(_playlist()), isNotNull);
    expect(errors, isEmpty);
    expect(find.text('已收藏到我的歌单'), findsOneWidget);
    expect(find.text('查看'), findsNothing);
    expect(find.text('已收藏'), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(SolarIconsBold.heart));
    expect(icon.color, Colors.red.shade600);
  });

  for (final (width, wideLayout) in [
    (320.0, false),
    (390.0, false),
    (420.0, true),
    (768.0, true),
    (1280.0, true),
  ]) {
    testWidgets('歌单操作适配 $width 宽度，收藏后显示状态', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final music = _Music()..pages[null] = ([_first], null);
      addTearDown(music.dispose);
      await tester.pumpApp(
        MaterialApp(
          home: PlaylistDetail(
            music: music,
            playlist: _playlist(),
            wideLayout: wideLayout,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('播放全部'), findsOneWidget);
      expect(find.text('收藏歌单'), findsOneWidget);
      final actionPosition = tester.getTopLeft(find.text('收藏歌单'));
      final titlePosition = tester.getTopLeft(find.text('远程歌单'));
      if (wideLayout && width - 48 >= 480) {
        expect(actionPosition.dx, greaterThan(titlePosition.dx));
      } else {
        expect(actionPosition.dy, greaterThan(titlePosition.dy));
      }
      await tester.tap(find.text('收藏歌单'));
      await tester.pumpAndSettle();
      expect(find.text('已收藏'), findsOneWidget);
      expect(music.collectedPlaylist(_playlist()), isNotNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('收藏歌单加载失败后可在详情页重试', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await music.collectPlaylist(_playlist());
    await tester.pumpApp(
      MaterialApp(
        home: Scaffold(body: LocalPlaylists(music: music)),
      ),
    );
    await tester.tap(find.text('远程歌单'));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    music.pages[null] = ([_first], null);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
  });

  test('保存失败时撤销收藏，可再次尝试', () async {
    final music = _Music(storage: _FailingStorage())
      ..pages[null] = ([_first], null);
    addTearDown(music.dispose);
    await expectLater(music.collectPlaylist(_playlist()), throwsStateError);
    expect(music.collectedPlaylist(_playlist()), isNull);
    await expectLater(music.collectPlaylist(_playlist()), throwsStateError);
    expect(music.requests, isEmpty);
  });
}
