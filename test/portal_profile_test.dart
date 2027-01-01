import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_profile_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ProfileApi extends ApiClient {
  final calls = <String>[];
  final bodies = <Map<String, Object?>>[];

  @override
  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, Object?> body = const {},
    bool auth = true,
  ]) async {
    calls.add(path);
    bodies.add(body);
    if (path == 'portal/captcha/generate') {
      const image =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aKsAAAAASUVORK5CYII=';
      return {
        'width': 200,
        'height': 100,
        'puzzleSize': 20,
        'y': 10,
        'backgroundImage': image,
        'puzzleImage': image,
        'captchaId': 'id',
      };
    }
    if (path == 'portal/captcha/verify') return {'captchaToken': 'verified'};
    if (path == 'portal/auth/email') return {'email': body['email']};
    return {};
  }
}

void main() {
  late _ProfileApi api;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    api = _ProfileApi();
    Portal.configureApi(api);
    await Portal.acceptLogin({
      'email': 'old@example.com',
      'nickname': '旧昵称',
      'token': 'token',
      'id': 1,
    });
  });
  tearDown(Portal.resetForTest);

  testWidgets('个人中心退出登录需要确认', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalProfilePage())),
      ),
    );
    await tester.ensureVisible(find.text('退出登录'));
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(Portal.isLoggedIn, isTrue);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(Portal.isLoggedIn, isTrue);
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出登录').last);
    await tester.pumpAndSettle();
    expect(Portal.isLoggedIn, isFalse);
  });

  testWidgets('修改昵称会更新资料和本地会话', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalProfilePage())),
      ),
    );
    await tester.tap(find.text('昵称'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新昵称');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('新昵称'), findsOneWidget);
    expect(Portal.session.value?.nickname, '新昵称');
    expect(
      (await SharedPreferences.getInstance()).getString(Portal.storageKey),
      contains('新昵称'),
    );
    expect(api.calls, ['portal/auth/nickname']);
    Portal.resetForTest();
  });

  testWidgets('换邮箱必须先完成滑动验证才能发送验证码', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalProfilePage())),
      ),
    );
    await tester.tap(find.text('邮箱'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'OldPass1');
    await tester.enterText(fields.at(1), 'new@example.com');
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(api.calls, ['portal/captcha/generate']);
    expect(find.text('滑动验证'), findsOneWidget);
    await tester.drag(find.byType(Slider), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(api.calls, [
      'portal/captcha/generate',
      'portal/captcha/verify',
      'portal/auth/email/send-code',
    ]);
    expect(api.bodies.last['captchaToken'], 'verified');
    await tester.enterText(fields.at(2), '123456');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(Portal.session.value?.email, 'new@example.com');
    expect(api.calls.last, 'portal/auth/email');
    Portal.resetForTest();
  });

  testWidgets('修改密码必须先完成滑动验证', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: PortalProfilePage())),
      ),
    );
    await tester.tap(find.text('修改密码'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'OldPass1');
    await tester.enterText(fields.at(1), 'NewPass1');
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(api.calls, ['portal/captcha/generate']);
    await tester.drag(find.byType(Slider), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(api.calls, [
      'portal/captcha/generate',
      'portal/captcha/verify',
      'portal/auth/password',
    ]);
    expect(api.bodies.last['captchaToken'], 'verified');
    Portal.resetForTest();
  });
}
