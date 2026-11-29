import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('首次使用须输入确认语并同意，之后启动不再显示声明', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var initializations = 0;
    Widget app() => MaterialApp(
      home: UsageStatementGate(
        onAccepted: () async => initializations++,
        child: const Scaffold(body: Text('应用首页')),
      ),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('使用声明'), findsOneWidget);
    expect(find.text('应用首页'), findsNothing);
    expect(initializations, 0);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    await tester.enterText(find.byType(TextField), '同意');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), '我已阅读并同意');
    await tester.pump();
    await tester.ensureVisible(find.text('同意并继续'));
    await tester.tap(find.text('同意并继续'));
    await tester.pumpAndSettle();
    expect(find.text('应用首页'), findsOneWidget);
    expect(initializations, 1);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        UsageStatementGate.preferenceKey,
      ),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('使用声明'), findsNothing);
    expect(find.text('应用首页'), findsOneWidget);
    expect(initializations, 2);
  });
}
