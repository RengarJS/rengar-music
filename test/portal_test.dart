import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';

void main() {
  testWidgets('我的页面校验登录表单', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '登录'));
    await tester.pump();
    expect(find.text('请输入有效邮箱和密码'), findsOneWidget);
    expect(Portal.session.value, isNull);
  });

  testWidgets('邮箱注册校验密码和六位验证码，切回登录保留邮箱', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('去注册'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    expect(find.text('请输入有效邮箱'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'me@example.com');
    await tester.enterText(fields.at(1), 'abc123');
    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();
    expect(find.textContaining('密码须包含'), findsOneWidget);
    await tester.enterText(fields.at(1), 'Abc123');
    await tester.enterText(fields.last, '01234');
    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 6 位邮箱验证码'), findsOneWidget);
    await tester.tap(find.text('去登录'));
    await tester.pumpAndSettle();
    expect(find.text('me@example.com'), findsOneWidget);
    expect(fields, findsNWidgets(2));
  });

  testWidgets('登录后显示邮箱，退出或到期后清除令牌', (tester) async {
    addTearDown(Portal.logout);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    const login = {'email': 'me@example.com', 'token': 'test'};
    expect(
      () => Portal.acceptLogin({'email': 'me@example.com'}),
      throwsFormatException,
    );
    Portal.acceptLogin(login);
    await tester.pump();
    expect(find.text('me@example.com'), findsOneWidget);
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(Portal.session.value, isNull);
    Portal.acceptLogin(login);
    await tester.pump(const Duration(hours: 23));
    expect(Portal.session.value?.token, 'test');
    await tester.pump(const Duration(hours: 1));
    expect(Portal.session.value, isNull);
    expect(find.text('登录'), findsOneWidget);
  });
}
