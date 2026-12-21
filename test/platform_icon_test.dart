import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/song_item.dart';

void main() {
  testWidgets('已知平台使用本地图标，其他平台保留标识', (tester) async {
    for (final id in ['tx', 'wy', 'kg', 'kw', 'mg', 'qs', 'custom']) {
      await tester.pumpWidget(
        MaterialApp(home: Center(child: SongPlatformBadge(id: id))),
      );
      if (id == 'custom') {
        expect(find.text(id), findsOneWidget);
      } else {
        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, AssetImage('assets/platform_icons/$id.png'));
      }
    }
  });
}
