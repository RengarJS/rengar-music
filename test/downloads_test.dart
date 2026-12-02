import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RealHttpOverrides extends HttpOverrides {}

Future<void> waitUntil(bool Function() condition) async {
  for (var i = 0; i < 200 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const song = Song(
    id: '1',
    title: '歌曲',
    artist: '歌手',
    source: 'test',
    sourceId: 'source',
  );

  test('下载携带请求头并展示进度，完成后恢复记录和删除文件', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-download-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final release = Completer<void>();
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    String? header;
    server.listen((request) async {
      header = request.headers.value('authorization');
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = 6;
      request.response.add([1, 2, 3]);
      await request.response.flush();
      await release.future;
      request.response.add([4, 5, 6]);
      await request.response.close();
    });
    final storage = MusicStorage();
    String? resolvedQuality;
    final manager = DownloadManager(
      storage: storage,
      directory: () async => dir,
      resolve: (song, quality) async {
        resolvedQuality = quality;
        return DownloadAddress('http://127.0.0.1:${server.port}/song', {
          'Authorization': 'token',
        });
      },
    );
    await HttpOverrides.runZoned(
      () async {
        expect(await manager.enqueue(song, 'flac'), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(
          manager.tasks.single.received,
          3,
          reason:
              '${manager.tasks.single.status} ${manager.tasks.single.error}',
        );
        final task = manager.tasks.single;
        expect(task.total, 6);
        expect(task.status, DownloadStatus.downloading);
        expect(resolvedQuality, 'flac');
        expect(header, 'token');
        expect(await manager.enqueue(song, 'flac'), isFalse);
        release.complete();
        await waitUntil(() => task.status == DownloadStatus.completed);
        await waitUntil(
          () => File('${dir.path}/downloads/${task.fileName}').existsSync(),
        );
        expect(
          await File('${dir.path}/downloads/${task.fileName}').readAsBytes(),
          [1, 2, 3, 4, 5, 6],
        );
        // Wait for the final persisted snapshot before simulating an app restart.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final restored = DownloadManager(
          storage: storage,
          directory: () async => dir,
          resolve: (_, _) async => throw StateError('unused'),
        );
        await restored.load();
        expect(restored.tasks.single.status, DownloadStatus.completed);
        expect(restored.tasks.single.quality, 'flac');
        await restored.remove(restored.tasks.single);
        expect(Directory('${dir.path}/downloads').listSync(), isEmpty);
        restored.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
    manager.dispose();
  });

  test('本地文件被删除后标记为缺失，重新下载后恢复', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-missing-');
    final storage = MusicStorage();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = 6;
      request.response.add([1, 2, 3, 4, 5, 6]);
      await request.response.close();
    });
    await HttpOverrides.runZoned(
      () async {
        final manager = DownloadManager(
          storage: storage,
          directory: () async => dir,
          resolve: (_, _) async =>
              DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
        );
        expect(await manager.enqueue(song, '320k'), isTrue);
        await waitUntil(() => manager.tasks.single.status == DownloadStatus.completed);
        final task = manager.tasks.single;
        final file = File('${dir.path}/downloads/${task.fileName}');
        expect(await file.exists(), isTrue);

        await file.delete();
        await manager.verifyFiles();
        expect(task.status, DownloadStatus.missing);
        expect(task.error, contains('文件不存在'));
        expect(await manager.fileFor(task), isNull);
        manager.dispose();

        final restored = DownloadManager(
          storage: storage,
          directory: () async => dir,
          resolve: (_, _) async =>
              DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
        );
        await restored.load();
        expect(restored.tasks.single.status, DownloadStatus.missing);
        await restored.retry(restored.tasks.single);
        await waitUntil(
          () => restored.tasks.single.status == DownloadStatus.completed,
        );
        expect(await File('${dir.path}/downloads/${restored.tasks.single.fileName}').exists(), isTrue);
        restored.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

  test('中断的任务恢复为失败状态并可以重试', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-download-');
    final storage = MusicStorage();
    final pending = Completer<DownloadAddress>();
    final manager = DownloadManager(
      storage: storage,
      directory: () async => dir,
      resolve: (_, _) => pending.future,
    );
    expect(await manager.enqueue(song, '320k'), isTrue);
    manager.dispose();
    final restored = DownloadManager(
      storage: storage,
      directory: () async => dir,
      resolve: (_, _) async => throw const FormatException(),
    );
    await restored.load();
    expect(restored.tasks.single.status, DownloadStatus.failed);
    expect(restored.tasks.single.error, contains('中断'));
    await restored.retry(restored.tasks.single);
    await waitUntil(
      () => restored.tasks.single.status == DownloadStatus.failed,
    );
    expect(restored.tasks.single.error, contains('下载失败'));
    await restored.remove(restored.tasks.single);
    restored.dispose();
    await dir.delete(recursive: true);
  });

  test('下载任务按平台、歌曲 ID 和音质去重，不受音源插件影响', () async {
    SharedPreferences.setMockInitialValues({});
    final pending = Completer<DownloadAddress>();
    final manager = DownloadManager(
      storage: MusicStorage(),
      resolve: (_, _) => pending.future,
    );
    const samePlatformOtherPlugin = Song(
      id: '1',
      title: '歌曲',
      artist: '歌手',
      source: 'test',
      sourceId: 'other',
    );
    const otherPlatform = Song(
      id: '1',
      title: '歌曲',
      artist: '歌手',
      source: 'kw',
      sourceId: 'source',
    );
    expect(await manager.enqueue(song, '320k'), isTrue);
    expect(await manager.enqueue(samePlatformOtherPlugin, '320k'), isFalse);
    expect(await manager.enqueue(song, 'flac'), isTrue);
    expect(await manager.enqueue(otherPlatform, '320k'), isTrue);
    expect(manager.tasks, hasLength(3));
    manager.dispose();
  });
}
