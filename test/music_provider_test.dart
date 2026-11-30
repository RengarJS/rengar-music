import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';

import 'playback_test.dart' show FakePlayer;

void main() {
  testWidgets('不同组件共享控制器并通过 Riverpod 接收状态变化', (tester) async {
    final music = MusicController(player: FakePlayer());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [musicControllerOverrideProvider.overrideWithValue(music)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final name in ['页面一', '页面二'])
                  Consumer(
                    builder: (context, ref, _) {
                      final controller = ref.watch(musicControllerProvider);
                      return Text('$name：${controller.playbackMode.name}');
                    },
                  ),
                Consumer(
                  builder: (context, ref, _) => TextButton(
                    onPressed: () => ref
                        .read(musicControllerProvider)
                        .setPlaybackMode(PlaybackMode.shuffle),
                    child: const Text('切换模式'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('页面一：sequential'), findsOneWidget);
    expect(find.text('页面二：sequential'), findsOneWidget);
    await tester.tap(find.text('切换模式'));
    await tester.pump();
    expect(find.text('页面一：shuffle'), findsOneWidget);
    expect(find.text('页面二：shuffle'), findsOneWidget);
    expect(music.playbackMode, PlaybackMode.shuffle);

    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });
}
