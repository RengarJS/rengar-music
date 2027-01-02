import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/home.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends ApiClient {
  @override
  Future<bool> postBool(
    String path, [
    Map<String, Object?> body = const {},
    bool auth = true,
    String? token,
  ]) async => true;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    Portal.configureApi(_Api());
  });
  tearDown(Portal.resetForTest);

  for (final device in [DeviceType.pc, DeviceType.pad]) {
    testWidgets('$device 侧栏账号入口支持登录、个人中心和退出', (tester) async {
      var profileOpened = false;
      final theme = AppThemeController();
      addTearDown(theme.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: device,
                operatingSystem: 'test',
                operatingSystemVersion: '',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MusicSidebarNavigation(
                selectedIndex: 0,
                onDestinationSelected: (_) {},
                themeController: theme,
                onSettings: () {},
                onProfile: () => profileOpened = true,
                extended: device == DeviceType.pc,
                width: device == DeviceType.pc ? 144 : 56,
                indicatorExtension: device == DeviceType.pc ? 80 : 0,
              ),
            ),
          ),
        ),
      );
      final themeButton = find.byTooltip('主题');
      final account = find.byTooltip('用户');
      expect(
        tester.getCenter(themeButton).dy,
        lessThan(tester.getCenter(account).dy),
      );
      expect(
        tester.getCenter(account).dy,
        lessThan(tester.getCenter(find.byTooltip('设置')).dy),
      );
      await tester.tap(themeButton);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('sidebar_theme_popover')),
        findsOneWidget,
      );
      expect(find.text('跟随系统'), findsOneWidget);
      expect(find.text('浅色'), findsOneWidget);
      expect(find.text('深色'), findsOneWidget);
      expect(
        tester.getCenter(find.byKey(const ValueKey('sidebar_theme_popover'))).dx,
        greaterThan(tester.getCenter(themeButton).dx),
      );
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(theme.mode, ThemeMode.dark);
      await tester.tap(find.text('胭脂红'));
      await tester.pumpAndSettle();
      expect(theme.color, AppThemeColor.rouge);
      Navigator.of(tester.element(find.text('浅色'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text('邮箱登录'), findsOneWidget);
      Navigator.of(tester.element(find.text('邮箱登录'))).pop();
      await tester.pumpAndSettle();
      await Portal.acceptLogin({
        'email': 'test@example.com',
        'nickname': '测试',
        'token': 'token',
      });
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text('个人中心'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect(
        tester.getCenter(find.text('个人中心')).dx,
        greaterThan(tester.getCenter(account).dx),
      );
      await tester.tap(find.text('个人中心'));
      await tester.pumpAndSettle();
      expect(profileOpened, isTrue);
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      expect(Portal.isLoggedIn, isTrue);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(Portal.isLoggedIn, isTrue);
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('退出登录').last);
      await tester.pumpAndSettle();
      expect(Portal.isLoggedIn, isFalse);
    });
  }
}
