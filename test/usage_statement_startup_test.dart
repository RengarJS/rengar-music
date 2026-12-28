import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/startup_screen.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('已同意时等待音乐数据初始化完成后显示首页', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final initialization = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: UsageStatementGate(
          onAccepted: () => initialization.future,
          child: const Text('首页'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StartupScreen), findsOneWidget);
    expect(find.text('首页'), findsNothing);

    initialization.complete();
    await tester.pump();
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('初始化失败后可以重新加载', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: UsageStatementGate(
          onAccepted: () async {
            if (++attempts == 1) throw StateError('failed');
          },
          child: const Text('首页'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsNothing);
    await tester.tap(find.byTooltip('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('首次同意后也等待初始化完成', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final initialization = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: UsageStatementGate(
          onAccepted: () => initialization.future,
          child: const Text('首页'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '我已阅读并同意');
    await tester.pump();
    await tester.tap(find.text('同意并继续'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(StartupScreen), findsOneWidget);
    expect(find.text('首页'), findsNothing);

    initialization.complete();
    await tester.pump();
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('预读已同意状态时立即开始初始化并无缝进入首页', (tester) async {
    final initialization = Completer<void>();
    var called = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: UsageStatementGate(
          initialAccepted: true,
          onAccepted: () {
            called++;
            return initialization.future;
          },
          child: const Text('首页'),
        ),
      ),
    );
    expect(called, 1);
    expect(find.byType(StartupScreen), findsOneWidget);
    expect(find.text('首页'), findsNothing);

    initialization.complete();
    await tester.pump();
    expect(find.text('首页'), findsOneWidget);
  });
}
