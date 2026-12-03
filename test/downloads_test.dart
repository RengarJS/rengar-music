import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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

  test('下载记录在目录变更后仍读取各自位置，包括旧版记录', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('rengar-locations-');
    addTearDown(() => root.delete(recursive: true));
    final old = await Directory('${root.path}/RengarMusic').create();
    final first = await Directory('${root.path}/first').create();
    final second = await Directory('${root.path}/second').create();
    final tasks = [
      DownloadTask(id: '1', song: song, quality: null)
        ..fileName = '1.mp3'
        ..status = DownloadStatus.completed,
      DownloadTask(id: '2', song: song, quality: null)
        ..fileName = '2.mp3'
        ..directory = first.path
        ..status = DownloadStatus.completed,
      DownloadTask(id: '3', song: song, quality: null)
        ..fileName = '3.mp3'
        ..directory = second.path
        ..status = DownloadStatus.completed,
    ];
    for (final (index, dir) in [old, first, second].indexed) {
      await File('${dir.path}/${tasks[index].fileName}')
          .writeAsString('$index');
    }
    final storage = MusicStorage();
    await storage.saveDownloads({
      'version': 1,
      'directory': second.path,
      'tasks': tasks.map((task) => task.toJson()).toList(),
    });
    final manager = DownloadManager(
      storage: storage,
      directory: () async => root,
      resolve: (_, _) async => throw StateError('unused'),
    );
    await manager.load();
    expect(manager.selectedDirectory, second.path);
    for (final (index, task) in manager.tasks.indexed) {
      expect(task.status, DownloadStatus.completed);
      expect(await (await manager.fileFor(task))!.readAsString(), '$index');
    }
    await manager.remove(manager.tasks[1]);
    expect(await File('${first.path}/2.mp3').exists(), isFalse);
    expect(await File('${old.path}/1.mp3').exists(), isTrue);
    expect(await File('${second.path}/3.mp3').exists(), isTrue);
    manager.dispose();
  });

  test('macOS 下载目录设置持久化，切换只影响新任务', () async {
    if (!Platform.isMacOS) return;
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('rengar-setting-');
    final music = await Directory('${root.path}/Music').create();
    final custom = await Directory('${root.path}/custom').create();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('rengar_music/download_storage');
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'musicDirectory':
          return music.path;
        case 'chooseDirectory':
          return custom.path;
        case 'accessDirectory':
          return null;
      }
      throw MissingPluginException();
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.add([1, 2, 3]);
      await request.response.close();
    });
    final storage = MusicStorage();
    DownloadManager createManager() => DownloadManager(
      storage: storage,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
    );
    await HttpOverrides.runZoned(
      () async {
        final manager = createManager();
        expect(await manager.directoryLabel(), '${music.path}/RengarMusic');
        await manager.enqueue(song, null);
        await waitUntil(
          () => manager.tasks.single.status == DownloadStatus.completed,
        );
        final first = manager.tasks.single;
        expect(
          (await manager.fileFor(first))!.path,
          startsWith('${music.path}/RengarMusic/'),
        );
        expect(await manager.chooseDirectory(), isTrue);
        const another = Song(
          id: '2',
          title: '另一首',
          artist: '歌手',
          source: 'test',
        );
        await manager.enqueue(another, null);
        await waitUntil(
          () => manager.tasks.first.status == DownloadStatus.completed,
        );
        final second = manager.tasks.first;
        expect(
          (await manager.fileFor(second))!.path,
          startsWith('${custom.path}/'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        manager.dispose();

        final restored = createManager();
        await restored.load();
        expect(restored.selectedDirectory, custom.path);
        expect(
          restored.tasks.every(
            (task) => task.status == DownloadStatus.completed,
          ),
          isTrue,
        );
        await restored.resetDirectory();
        expect(await restored.directoryLabel(), '${music.path}/RengarMusic');
        expect(await restored.fileFor(restored.tasks.first), isNotNull);
        restored.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

  test('文件名包含平台和音质，并避免覆盖已有文件和并发下载', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('rengar-names-');
    final directory = await Directory('${root.path}/RengarMusic').create();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.add([1, 2, 3]);
      await request.response.close();
    });
    const base = '歌手 - 歌曲 - wy - 320K';
    for (var number = 1; number <= 10; number++) {
      final suffix = number == 1 ? '' : ' ($number)';
      await File('${directory.path}/$base$suffix.mp3').writeAsString('已有文件');
    }
    final storage = MusicStorage();
    DownloadManager createManager() => DownloadManager(
      storage: storage,
      directory: () async => root,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
    );
    const first = Song(id: '1', title: '歌曲', artist: '歌手', source: 'wy');
    const second = Song(id: '2', title: '歌曲', artist: '歌手', source: 'wy');
    const third = Song(id: '3', title: '歌曲', artist: '歌手', source: 'tx');
    await HttpOverrides.runZoned(
      () async {
        final manager = createManager();
        await Future.wait([
          manager.enqueue(first, '320k'),
          manager.enqueue(second, '320k'),
          manager.enqueue(third, 'flac'),
        ]);
        await waitUntil(
          () =>
              manager.tasks.length == 3 &&
              manager.tasks.every(
                (task) => task.status == DownloadStatus.completed,
              ),
        );
        expect(manager.tasks.map((task) => task.fileName).toSet(), {
          '$base (11).mp3',
          '$base (12).mp3',
          '歌手 - 歌曲 - tx - FLAC.mp3',
        });
        expect(
          await File('${directory.path}/$base.mp3').readAsString(),
          '已有文件',
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        manager.dispose();
        final restored = createManager();
        await restored.load();
        expect(
          restored.tasks.every(
            (task) => task.status == DownloadStatus.completed,
          ),
          isTrue,
        );
        for (final task in List.of(restored.tasks)) {
          expect(await (await restored.fileFor(task))!.readAsBytes(), [
            1,
            2,
            3,
          ]);
          await restored.remove(task);
        }
        expect(
          await File('${directory.path}/$base.mp3').readAsString(),
          '已有文件',
        );
        restored.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

  test('文件名清理非法字符并限制长度', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('rengar-safe-names-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.add([1]);
      await request.response.close();
    });
    final manager = DownloadManager(
      storage: MusicStorage(),
      directory: () async => root,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
    );
    await HttpOverrides.runZoned(
      () async {
        const unsafe = Song(
          id: '1',
          title: '../歌\\曲:*',
          artist: '歌/手?',
          source: 'wy',
        );
        final long = Song(
          id: '2',
          title: '🎵' * 100,
          artist: '歌' * 100,
          source: 'tx',
        );
        await manager.enqueue(unsafe, '320k');
        await manager.enqueue(long, 'flac');
        await waitUntil(
          () => manager.tasks.every(
            (task) => task.status == DownloadStatus.completed,
          ),
        );
        expect(
          manager.taskFor(unsafe, '320k')!.fileName,
          '歌 手 - 歌 曲 - wy - 320K.mp3',
        );
        expect(manager.taskFor(long, 'flac')!.fileName!.length, lessThan(150));
        manager.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

  test('下载过程中出现的同名歌词文件不会被覆盖或删除', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('rengar-sidecar-race-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.add([1]);
      await request.response.close();
    });
    final existing = File(
      '${root.path}/RengarMusic/歌手 - 歌曲 - test - 320K.lyrics.json',
    );
    final manager = DownloadManager(
      storage: MusicStorage(),
      directory: () async => root,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
      resolveLyrics: (_) async {
        await existing.writeAsString('用户文件');
        return {'lines': []};
      },
    );
    await HttpOverrides.runZoned(
      () async {
        await manager.enqueue(song, '320k');
        await waitUntil(
          () => manager.tasks.single.status == DownloadStatus.completed,
        );
        final task = manager.tasks.single;
        expect(task.hasLyrics, isFalse);
        expect(await manager.lyricsFor(task), isNull);
        await manager.remove(task);
        expect(await existing.readAsString(), '用户文件');
        manager.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

  test('Android 发布时出现同名文件不会覆盖或删除该文件', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('rengar-public-race-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const channel = MethodChannel('rengar_music/download_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final existing = File('${root.path}/external.mp3');
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'hasAccess':
          return true;
        case 'exists':
          return false;
        case 'write':
          await existing.writeAsString('用户文件');
          throw PlatformException(code: 'storage_error');
        case 'delete':
          throw StateError('不可删除未创建的文件');
      }
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.add([1]);
      await request.response.close();
    });
    final manager = DownloadManager(
      storage: MusicStorage(),
      directory: () async => root,
      androidPublicStorage: true,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
    );
    await HttpOverrides.runZoned(
      () async {
        await manager.enqueue(song, '320k');
        await waitUntil(
          () => manager.tasks.single.status == DownloadStatus.failed,
        );
        final task = manager.tasks.single;
        expect(task.fileName, isNull);
        await manager.remove(task);
        expect(await existing.readAsString(), '用户文件');
        manager.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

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
        expect(task.fileName, '歌手 - 歌曲 - test - FLAC.mp3');
        await waitUntil(
          () => File('${dir.path}/RengarMusic/${task.fileName}').existsSync(),
        );
        expect(
          await File('${dir.path}/RengarMusic/${task.fileName}').readAsBytes(),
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
        expect(
          (await restored.fileFor(restored.tasks.single))?.path,
          '${dir.path}/RengarMusic/${task.fileName}',
        );
        expect(
          await File('${dir.path}/RengarMusic/${task.fileName}').readAsBytes(),
          [1, 2, 3, 4, 5, 6],
        );
        await restored.remove(restored.tasks.single);
        expect(Directory('${dir.path}/RengarMusic').listSync(), isEmpty);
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
        await waitUntil(
          () => manager.tasks.single.status == DownloadStatus.completed,
        );
        final task = manager.tasks.single;
        final file = File('${dir.path}/RengarMusic/${task.fileName}');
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
        expect(
          await File(
            '${dir.path}/RengarMusic/${restored.tasks.single.fileName}',
          ).exists(),
          isTrue,
        );
        restored.dispose();
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
  });

  test('下载歌曲时保存歌词和封面，删除任务时一并删除', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-metadata-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.add(
        request.uri.path == '/cover' ? [4, 5, 6] : [1, 2, 3],
      );
      await request.response.close();
    });
    final songWithCover = song.withCover(
      'http://127.0.0.1:${server.port}/cover',
    );
    final manager = DownloadManager(
      storage: MusicStorage(),
      directory: () async => dir,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
      resolveLyrics: (_) async => {
        'lines': [
          {'startTimeMs': 1000, 'text': '歌词'},
        ],
      },
    );
    await HttpOverrides.runZoned(
      () async {
        await manager.enqueue(songWithCover, null);
        await waitUntil(
          () => manager.tasks.single.status == DownloadStatus.completed,
        );
        final task = manager.tasks.single;
        expect(await (await manager.coverFor(task))!.readAsBytes(), [4, 5, 6]);
        expect((await manager.lyricsFor(task))!['lines'][0]['text'], '歌词');
        final stem = task.fileName!.substring(
          0,
          task.fileName!.lastIndexOf('.'),
        );
        await manager.remove(task);
        expect(
          await File('${dir.path}/RengarMusic/$stem.cover').exists(),
          isFalse,
        );
        expect(
          await File('${dir.path}/RengarMusic/$stem.lyrics.json').exists(),
          isFalse,
        );
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
    manager.dispose();
  });

  test('公共下载目录中的文件可在缓存清除后恢复播放，并检测外部删除', () async {
    SharedPreferences.setMockInitialValues({});
    final cache = await Directory.systemTemp.createTemp('rengar-cache-');
    final public = await Directory.systemTemp.createTemp('rengar-public-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const channel = MethodChannel('rengar_music/download_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasAccess') return true;
      final args = Map<String, dynamic>.from(call.arguments as Map);
      final file = File('${public.path}/${args['name']}');
      switch (call.method) {
        case 'write':
          await File(args['path'] as String).copy(file.path);
          return true;
        case 'read':
          if (!await file.exists()) return false;
          await file.copy(args['path'] as String);
          return true;
        case 'exists':
          return file.exists();
        case 'delete':
          if (await file.exists()) await file.delete();
          return true;
      }
      return null;
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await server.close(force: true);
      await cache.delete(recursive: true);
      await public.delete(recursive: true);
    });
    server.listen((request) async {
      request.response.add([1, 2, 3]);
      await request.response.close();
    });
    final manager = DownloadManager(
      storage: MusicStorage(),
      directory: () async => cache,
      androidPublicStorage: true,
      resolve: (_, _) async =>
          DownloadAddress('http://127.0.0.1:${server.port}/song.mp3'),
      resolveLyrics: (_) async => {
        'lines': [
          {'startTimeMs': 0, 'text': '歌词'},
        ],
      },
    );
    await HttpOverrides.runZoned(
      () async {
        await manager.enqueue(song, null);
        await waitUntil(
          () => manager.tasks.single.status == DownloadStatus.completed,
        );
        final task = manager.tasks.single;
        final stem = task.fileName!.substring(
          0,
          task.fileName!.lastIndexOf('.'),
        );
        final publicAudio = File('${public.path}/${task.fileName}');
        expect(await publicAudio.readAsBytes(), [1, 2, 3]);
        expect(await File('${public.path}/$stem.lyrics.json').exists(), isTrue);
        await Directory('${cache.path}/RengarMusic').delete(recursive: true);
        expect(await (await manager.fileFor(task))!.readAsBytes(), [1, 2, 3]);
        expect((await manager.lyricsFor(task))!['lines'][0]['text'], '歌词');
        await publicAudio.delete();
        await manager.verifyFiles();
        expect(task.status, DownloadStatus.missing);
        await manager.remove(task);
        expect(
          await File('${public.path}/$stem.lyrics.json').exists(),
          isFalse,
        );
      },
      createHttpClient: (context) =>
          RealHttpOverrides().createHttpClient(context),
    );
    manager.dispose();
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
    final dir = await Directory.systemTemp.createTemp('rengar-download-');
    addTearDown(() => dir.delete(recursive: true));
    final pending = Completer<DownloadAddress>();
    final manager = DownloadManager(
      storage: MusicStorage(),
      directory: () async => dir,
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
