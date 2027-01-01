import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('进度单独保存，重启恢复且切歌不会沿用旧进度', () async {
    SharedPreferences.setMockInitialValues({
      'music.playback_queue': '{"positionMs":10}',
    });
    final storage = MusicStorage();
    expect((await storage.readPlaybackQueue())!['positionMs'], 10);
    await storage.savePlaybackQueue({'index': 0, 'positionMs': 0});
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getString('music.playback_queue');
    await storage.savePlaybackPosition(2000);
    expect(prefs.getString('music.playback_queue'), before);
    expect((await MusicStorage().readPlaybackQueue())!['positionMs'], 2000);
    await Future.wait([
      storage.savePlaybackPosition(4000),
      storage.savePlaybackQueue({'index': 1, 'positionMs': 0}),
    ]);
    expect((await MusicStorage().readPlaybackQueue())!['positionMs'], 0);
  });

  test('切歌释放旧代理，当前歌曲仍可请求缓存', () async {
    final dir = await Directory.systemTemp.createTemp('playback_test');
    final cache = AudioCache(directory: () async => dir, maxBytes: 1000000);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      client.close(force: true);
      cache.dispose();
      await dir.delete(recursive: true);
    });
    Future<int> status(Uri uri) async {
      final response = await (await client.getUrl(uri)).close();
      await response.drain<void>();
      return response.statusCode;
    }

    final urls = <Uri>[];
    for (var i = 0; i < 3; i++) {
      final file = await cache.fileFor([i]);
      await file.writeAsBytes([73, 68, 51, ...List.filled(200, 0)]);
      final source = await cache.isolatedSource(
        file: file,
        uri: Uri.parse('https://example.invalid/$i.mp3'),
        tag: 'track',
      );
      urls.add(source.uri);
      cache.retainPlaybackSource(source);
    }
    expect(await status(urls.last), anyOf(200, 206));
    expect(await status(urls.first), 404);
    expect(await status(urls[1]), 404);
  });
}
