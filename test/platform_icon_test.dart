import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/song_item.dart';

void main() {
  testWidgets('已知平台使用本地图标，其他平台保留标识', (tester) async {
    const expected = {
      'aggregate': 'aggregate.png',
      'tx': 'tx.png',
      'wy': 'wy.png',
      'kg': 'kg.png',
      'kw': 'kw.png',
      'mg': 'mg.png',
      'qs': 'qs.png',
      'am': 'apple.png',
    };
    for (final id in [...expected.keys, 'custom']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: SongPlatformBadge(id: id)),
        ),
      );
      final file = expected[id];
      if (file == null) {
        expect(find.text(id), findsOneWidget);
      } else {
        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, AssetImage('assets/platform_icons/$file'));
      }
    }
  });
}
