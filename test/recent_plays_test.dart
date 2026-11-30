import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/home.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_test.dart' show FakePlayer;

Song recentSong(String id, {String? url}) => Song(
  id: id,
  title: '歌曲$id',
  artist: '歌手',
  source: 'test',
  url: url ?? 'https://example.com/$id.mp3',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('播放记录按最近播放去重并持久化，失败的歌曲不记录', () async {
    final music = MusicController(player: FakePlayer());
    await music.initialize();
    final a = recentSong('a');
    final b = recentSong('b');
    await music.play(a);
    await music.play(b);
    await music.play(a);
    await music.play(recentSong('bad', url: 'file:///bad'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(music.recentPlays.map((song) => song.id), ['a', 'b']);

    final restored = MusicController(player: FakePlayer());
    await restored.initialize();
    expect(restored.recentPlays.map((song) => song.id), ['a', 'b']);
    expect(restored.recentPlays.first.title, '歌曲a');
    music.dispose();
    restored.dispose();
  });

  testWidgets('我的页面可进入最近播放，展示空状态和已播放歌曲', (tester) async {
    final music = MusicController(player: FakePlayer());
    final theme = AppThemeController();
    await music.initialize();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicControllerOverrideProvider.overrideWithValue(music)],
        child: MaterialApp(home: MusicHome(themeController: theme)),
      ),
    );
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    await tester.tap(find.text('最近播放'));
    await tester.pumpAndSettle();
    expect(find.text('还没有播放记录，去听听喜欢的音乐吧。'), findsOneWidget);
    await music.play(recentSong('a'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('歌曲  1'), findsOneWidget);
    expect(find.text('歌曲a'), findsWidgets);
    expect(find.text('播放全部'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
    theme.dispose();
  });
}
