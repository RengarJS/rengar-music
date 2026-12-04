import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/recommendations.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('仅网易云图片域名使用专用加载器', () {
    expect(
      artworkImageProvider('http://p1.music.126.net/cover.jpg'),
      isA<NeteaseArtworkImage>(),
    );
    expect(
      artworkImageProvider('https://p2.music.126.net/cover.jpg'),
      isA<NeteaseArtworkImage>(),
    );
    for (final url in [
      'https://music-file.y.qq.com/cover.jpg',
      'http://c1.kgimg.com/cover.jpg',
      'http://img1.kuwo.cn/cover.jpg',
      'https://d.musicapp.migu.cn/cover.jpg',
      'https://p3-luna.douyinpic.com/cover.jpg',
      'https://music.126.net.example.com/cover.jpg',
      'file://p1.music.126.net/cover.jpg',
    ]) {
      expect(artworkImageProvider(url), isA<NetworkImage>());
    }
  });

  test('本地文件封面使用文件加载器', () {
    final fileUri = File('cover.jpg').absolute.uri;
    expect(artworkImageProvider(fileUri.toString()), isA<FileImage>());
    expect(
      artworkImageProvider(fileUri.replace(host: 'localhost').toString()),
      isA<FileImage>(),
    );
  });

  test('网易云图片请求只发送浏览器 User-Agent 并成功解码', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final userAgents = <List<String>?>[];
      server.listen((request) async {
        userAgents.add(request.headers[HttpHeaders.userAgentHeader]);
        request.response.headers.contentType = ContentType('image', 'png');
        request.response.add(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
          ),
        );
        await request.response.close();
      });
      final provider = NeteaseArtworkImage(
        'http://127.0.0.1:${server.port}/cover.png',
      );
      final stream = provider.resolve(ImageConfiguration.empty);
      final completed = Completer<void>();
      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (image, _) {
          image.dispose();
          completed.complete();
        },
        onError: (Object error, StackTrace? stack) {
          completed.completeError(error, stack);
        },
      );
      stream.addListener(listener);
      try {
        await completed.future.timeout(const Duration(seconds: 5));
      } finally {
        stream.removeListener(listener);
        await provider.evict();
      }
      expect(userAgents, [
        <String>['Mozilla/5.0'],
      ]);
    }, _RealHttpOverrides());
  });

  testWidgets('发现页和播放页使用网易云图片加载器', (tester) async {
    const url = 'http://p1.music.126.net/cover.jpg';
    const song = Song(
      id: '1',
      title: '歌曲',
      artist: '歌手',
      source: 'wy',
      cover: url,
    );
    final music = MusicController();
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Column(
            children: [
              const SizedBox(width: 50, height: 50, child: Artwork(url: url)),
              MusicMiniPlayer(music: music).cover(context, song, 50),
            ],
          ),
        ),
      ),
    );
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(2));
    for (final image in images) {
      expect(image.image, isA<NeteaseArtworkImage>());
    }
    await tester.pumpAndSettle();
  });
}
