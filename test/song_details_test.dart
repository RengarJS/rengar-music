import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/song_item.dart';

void main() {
  testWidgets('歌曲平台和时长分别与标题和歌手对齐，即使歌名很长', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              child: SongDetails(
                song: Song(
                  id: '1',
                  title: '这是一首名字特别特别长的歌曲，应该被省略',
                  artist: '歌手',
                  source: 'wy',
                  duration: Duration(minutes: 3, seconds: 5),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final title = find.text('这是一首名字特别特别长的歌曲，应该被省略');
    final platform = find.byType(PlatformIcon);
    final artist = find.text('歌手');
    final duration = find.text('3:05');
    expect(
      tester.getCenter(title).dy,
      closeTo(tester.getCenter(platform).dy, 1),
    );
    expect(
      tester.getCenter(artist).dy,
      closeTo(tester.getCenter(duration).dy, 1),
    );
    expect(
      tester.getRect(title).right,
      lessThan(tester.getRect(platform).left),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('未知平台显示其标识，缺少平台和时长时不显示占位', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SongDetails(
                song: Song(
                  id: '1',
                  title: '歌曲一',
                  artist: '歌手',
                  source: 'custom',
                ),
              ),
              SongDetails(
                song: Song(id: '2', title: '歌曲二', artist: '歌手', source: ''),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('custom'), findsOneWidget);
    expect(find.byType(SongPlatformBadge), findsOneWidget);
    expect(find.byType(PlatformIcon), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
