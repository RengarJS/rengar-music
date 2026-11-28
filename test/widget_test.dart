import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('主要页面和搜索服务入口可访问', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RengarApp());
    await tester.pumpAndSettle();
    expect(find.text('发现好音乐'), findsOneWidget);
    await tester.tap(find.text('音源'));
    await tester.pumpAndSettle();
    expect(find.text('导入本地音源'), findsOneWidget);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('搜索服务'), findsOneWidget);
  });
}
