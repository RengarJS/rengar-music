import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/recommendations.dart';

void main() {
  test('仅网易云图片域名使用浏览器 User-Agent', () {
    const headers = {'User-Agent': 'Mozilla/5.0'};
    expect(artworkRequestHeaders('http://p1.music.126.net/cover.jpg'), headers);
    expect(
      artworkRequestHeaders('https://p2.music.126.net/cover.jpg'),
      headers,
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
      expect(artworkRequestHeaders(url), isNull);
    }
  });

  testWidgets('发现页和播放页将请求头传给图片加载器', (tester) async {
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
      expect((image.image as NetworkImage).headers, {
        'User-Agent': 'Mozilla/5.0',
      });
    }
    await tester.pumpAndSettle();
  });
}
