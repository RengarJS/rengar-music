import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/queue_sheet.dart';

const song = Song(id: '1', title: '歌曲', artist: '歌手', source: 'test');

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _Downloads extends DownloadManager {
  _Downloads(this.task)
    : super(
        storage: MusicStorage(),
        resolve: (_, _) async => const DownloadAddress(''),
      );

  final DownloadTask task;

  @override
  List<DownloadTask> get tasks => [task];
  @override
  bool get canChangeDirectory => false;
  @override
  Future<void> verifyFiles() async {}
  @override
  Future<File?> coverFor(DownloadTask task) async => null;
}

class _Music extends MusicController {
  _Music({super.downloadManager}) : super(player: _Player());

  final playedIndices = <int>[];
  DownloadTask? playedDownload;

  @override
  int addToQueue(
    Song song, {
    bool next = false,
    PlaylistEntry? playlist,
    String? localPlaylistId,
  }) {
    queue = [song];
    return 0;
  }

  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {
    playedIndices.add(index);
  }

  @override
  Future<bool> playDownload(DownloadTask task) async {
    playedDownload = task;
    return true;
  }
}

void main() {
  testWidgets('本地歌曲保留下载菜单并禁用', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            AppDeviceInfo(
              type: DeviceType.mobile,
              operatingSystem: 'test',
              operatingSystemVersion: '',
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: QueueSongTile(
              music: music,
              localPlaylistId: LocalPlaylist.localId,
              song: const Song(
                id: 'local.mp3',
                title: '歌曲',
                artist: '本地歌曲',
                source: 'local',
              ),
              child: const Text('歌曲'),
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.text('歌曲'));
    await tester.pumpAndSettle();
    expect(
      find.text('打开文件位置'),
      Platform.isMacOS || Platform.isWindows ? findsOneWidget : findsNothing,
    );
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, '下载')).enabled,
      isFalse,
    );
  });

  testWidgets('添加到播放列表不切歌，重复添加时提示已存在', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            AppDeviceInfo(
              type: DeviceType.mobile,
              operatingSystem: 'test',
              operatingSystemVersion: '',
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: QueueSongTile(
              music: music,
              song: song,
              child: const Text('歌曲'),
            ),
          ),
        ),
      ),
    );
    for (final message in ['已添加到播放列表', '歌曲已在播放列表中']) {
      await tester.longPress(find.text('歌曲'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ListTile>(find.widgetWithText(ListTile, '下载')).enabled,
        isFalse,
      );
      await tester.tap(find.text('添加到播放列表'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(music.queue, [song]);
      expect(music.playedIndices, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('歌曲列表连续点击只播放一次，间隔后可再次播放', (tester) async {
    final music = _Music();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: QueueSongTile(
              music: music,
              song: song,
              child: const Text('歌曲'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲'));
    await tester.tap(find.text('歌曲'));
    expect(music.queue, [song]);
    expect(music.playedIndices, [0]);
    await tester.pump(const Duration(milliseconds: 620));
    await tester.tap(find.text('歌曲'));
    expect(music.playedIndices, [0, 0]);
  });

  testWidgets('播放队列单击播放对应歌曲', (tester) async {
    final music = _Music()..queue = [song];
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPlaybackQueue(context, music),
                child: const Text('打开队列'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开队列'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌曲'));
    expect(music.playedIndices, [0]);
  });

  for (final type in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
    testWidgets('$type 播放列表按设备类型显示', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final music = _Music()..queue = [song];
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPlaybackQueue(context, music),
                  child: const Text('打开队列'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开队列'));
      await tester.pumpAndSettle();

      final header = tester.getRect(find.text('播放列表 (1)'));
      if (type == DeviceType.mobile) {
        expect(header.left, lessThan(300));
      } else {
        expect(header.left, greaterThan(300));
        expect(header.top, lessThan(80));
      }
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.text('播放列表 (1)'))).pop();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('已下载歌曲单击播放本地文件', (tester) async {
    final task = DownloadTask(id: '1', song: song, quality: null)
      ..status = DownloadStatus.completed;
    final music = _Music(downloadManager: _Downloads(task));
    addTearDown(music.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: DownloadsView(music: music)),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('歌曲'));
    await tester.pump();
    expect(music.playedDownload, same(task));
  });
}
