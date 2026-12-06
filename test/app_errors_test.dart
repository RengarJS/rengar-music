import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('应用错误统一显示顶部提示，最多两行并省略', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RengarApp());
    final message = '错误信息' * 100;
    AppErrors.report(FormatException(message));
    await tester.pump();
    await tester.pump();
    final text = tester.widget<Text>(find.text(message));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.getTopLeft(find.text(message)).dy, lessThan(100));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('已报告的插件错误和取消操作不会重复报告', () async {
    final messages = <String>[];
    final subscription = AppErrors.stream.listen(messages.add);
    AppErrors.report(const CeruPluginException('插件错误'));
    AppErrors.report(CeruOperationCancelled());
    await Future<void>.delayed(Duration.zero);
    expect(messages, isEmpty);
    await subscription.cancel();
  });
}
