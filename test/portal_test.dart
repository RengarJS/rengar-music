import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/portal_validation.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CaptchaApi extends ApiClient {
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?> body = const {},
    bool auth = true,
  ]) async {
    calls.add(path);
    throw Exception('test');
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
  });

  tearDown(() {
    Portal.resetForTest();
  });

  testWidgets('未登录卡片在宽窄布局中展示登录入口', (tester) async {
    for (final width in [320.0, 700.0]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Center(
                child: SizedBox(width: width, child: const PortalAccountCard()),
              ),
            ),
          ),
        ),
      );
      final title = find.text('登录后同步音乐记录');
      final button = find.widgetWithText(FilledButton, '立即登录');
      expect(title, findsOneWidget);
      expect(find.text('登录后同步歌单与听歌记录'), findsOneWidget);
      expect(button, findsOneWidget);
      expect(
        tester.widget<EmptyStateView>(find.byType(EmptyStateView)).framed,
        isTrue,
      );
      expect(
        tester.getTopLeft(button).dy,
        greaterThan(tester.getBottomLeft(title).dy),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('我的页面校验登录表单', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await tester.tap(find.text('立即登录'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(GlassAlertDialog),
        matching: find.widgetWithText(FilledButton, '登录'),
      ),
    );
    await tester.pump();
    expect(find.text('请输入有效邮箱'), findsOneWidget);
    expect(Portal.session.value, isNull);
  });

  testWidgets('邮箱注册校验密码和六位验证码，切回登录保留邮箱', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await tester.tap(find.text('立即登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('去注册'));
    await tester.pumpAndSettle();
    expect(find.text(portalPasswordHint), findsOneWidget);
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    expect(find.text('请输入有效邮箱'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '小猫');
    await tester.enterText(fields.at(1), 'me@example.com');
    await tester.enterText(fields.at(2), 'abc123');
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(find.text(portalPasswordHint), findsNWidgets(2));
    expect(find.text('滑动验证'), findsNothing);
    await tester.enterText(fields.at(2), 'Abc123');
    await tester.enterText(fields.last, '01234');
    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 6 位邮箱验证码'), findsOneWidget);
    await tester.tap(find.text('去登录'));
    await tester.pumpAndSettle();
    expect(find.text('me@example.com'), findsOneWidget);
    expect(fields, findsNWidgets(2));
  });

  test('邮箱和密码格式边界', () {
    for (final email in ['a@example.com', 'a.b+tag@sub.example.com']) {
      expect(validPortalEmail(email), isTrue, reason: email);
    }
    for (final email in [
      'a..b@example.com',
      'a@-example.com',
      'a@example.123',
      'a@例子.com',
      '${'a' * 243}@example.com',
    ]) {
      expect(validPortalEmail(email), isFalse, reason: email);
    }
    for (final password in ['Ab1', 'Ab1${'界' * 23}']) {
      expect(validPortalPassword(password), isTrue, reason: password);
    }
    for (final password in ['abc1', 'ABC1', 'Abc', 'Ab1${'界' * 24}']) {
      expect(validPortalPassword(password), isFalse, reason: password);
    }
  });

  testWidgets('登录只校验邮箱，空密码也会进入验证流程', (tester) async {
    final api = _CaptchaApi();
    Portal.configureApi(api);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await tester.tap(find.text('立即登录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'me@example.com');
    await tester.tap(find.widgetWithText(FilledButton, '登录'));
    await tester.pumpAndSettle();
    expect(api.calls, ['portal/captcha/generate']);
  });

  testWidgets('手机登录和注册使用二级页面并支持返回', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.mobile,
              operatingSystem: 'ios',
              operatingSystemVersion: '',
              isSimulator: true,
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await tester.tap(find.text('立即登录'));
    await tester.pumpAndSettle();
    expect(find.byType(GlassAlertDialog), findsNothing);
    expect(find.text('邮箱登录'), findsOneWidget);
    await tester.tap(find.text('去注册'));
    await tester.pumpAndSettle();
    expect(find.text('邮箱注册'), findsOneWidget);
    await tester.tap(find.text('注册'));
    await tester.pump();
    expect(find.text('请输入有效邮箱'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('立即登录'), findsOneWidget);
  });

  for (final type in [DeviceType.pad, DeviceType.pc]) {
    testWidgets('$type 登录和注册使用弹窗', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: '',
                isSimulator: true,
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: PortalAccountCard())),
        ),
      );
      await tester.tap(find.text('立即登录'));
      await tester.pumpAndSettle();
      expect(find.byType(GlassAlertDialog), findsOneWidget);
      await tester.tap(find.text('去注册'));
      await tester.pumpAndSettle();
      expect(find.text('邮箱注册'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(GlassAlertDialog), findsNothing);
    });
  }

  testWidgets('登录后显示昵称并支持退出与到期清理', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalAccountCard())),
      ),
    );
    await expectLater(
      Portal.acceptLogin({'email': 'me@example.com'}),
      throwsFormatException,
    );
    final prefs = await SharedPreferences.getInstance();
    final expiry = DateTime.now().toUtc().add(const Duration(hours: 2));
    await Portal.acceptLogin({
      'id': 7,
      'email': 'me@example.com',
      'token': 'test-token',
      'expiresAt': expiry.toIso8601String(),
    }, prefs: prefs);
    await tester.pump();
    expect(find.text('未设置昵称'), findsOneWidget);
    expect(find.text('me@example.com'), findsNothing);
    expect(prefs.getString(Portal.storageKey), contains('test-token'));

    await Portal.acceptLogin({
      'id': 7,
      'email': 'me@example.com',
      'nickname': '小猫',
      'token': 'test-token',
      'expiresAt': expiry.toIso8601String(),
    }, prefs: prefs);
    await tester.pump();
    expect(find.text('小猫'), findsOneWidget);
    expect(find.text('me@example.com'), findsNothing);

    await Portal.logout(remote: false, prefs: prefs);
    await tester.pumpAndSettle();
    expect(Portal.session.value, isNull);
    expect(prefs.getString(Portal.storageKey), isNull);
    expect(find.text('立即登录'), findsOneWidget);
  });

  test('持久化登录态在重启后通过 /portal/auth/me 校验续期，退出调用服务端注销，401 自动清理', () async {
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var meStatus = 200;
    final logoutTokens = <String?>[];
    server.listen((request) async {
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      if (request.uri.path == '/portal/auth/logout') {
        logoutTokens.add(auth);
        request.response.statusCode = 200;
        request.response.add(utf8.encode('{"code":"000000","data":true}'));
      } else if (request.uri.path == '/portal/auth/me') {
        request.response.statusCode = meStatus;
        if (meStatus == 200) {
          final renewed = DateTime.now().toUtc().add(const Duration(days: 30));
          request.response.add(
            utf8.encode(
              jsonEncode({
                'code': '000000',
                'data': {
                  'id': 9,
                  'email': 'synced@example.com',
                  'expiresAt': renewed.toIso8601String(),
                },
              }),
            ),
          );
        } else {
          request.response.add(
            utf8.encode('{"code":"401","message":"unauthorized","data":null}'),
          );
        }
      }
      await request.response.close();
    });
    Portal.configureApi(
      ApiClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        tokenProvider: () => Portal.session.value?.token,
        onUnauthorized: () => Portal.logout(remote: false),
      ),
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      Portal.storageKey,
      jsonEncode({
        'email': 'old@example.com',
        'token': 'saved-tok',
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(days: 1))
            .toIso8601String(),
      }),
    );

    await Portal.initialize(prefs: prefs, verifyRemote: true);
    expect(Portal.session.value?.email, 'synced@example.com');
    expect(Portal.session.value?.userId, 9);

    await Portal.logout(prefs: prefs);
    expect(Portal.session.value, isNull);
    expect(prefs.getString(Portal.storageKey), isNull);
    expect(logoutTokens, ['Bearer saved-tok']);

    await Portal.acceptLogin({
      'id': 9,
      'email': 'synced@example.com',
      'token': 'expired-tok',
      'expiresAt': DateTime.now()
          .toUtc()
          .add(const Duration(days: 1))
          .toIso8601String(),
    }, prefs: prefs);
    meStatus = 401;
    final ok = await Portal.refreshSession(prefs: prefs);
    expect(ok, isFalse);
    expect(Portal.session.value, isNull);
    expect(prefs.getString(Portal.storageKey), isNull);
  });
}
