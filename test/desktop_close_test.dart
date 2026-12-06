import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/desktop_close.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('desktop_close_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('记住最小化后直接执行，设置中可恢复询问', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    final key = GlobalKey<NavigatorState>();
    final controller = DesktopCloseController(key, channel: channel);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: DesktopCloseSetting()),
      ),
    );
    await tester.pumpAndSettle();

    controller.requestClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('记住我的选择'));
    await tester.tap(find.text('最小化').last);
    await tester.pumpAndSettle();
    expect(calls, ['minimize']);
    expect(
      (await SharedPreferences.getInstance()).getString(
        DesktopCloseController.preferenceKey,
      ),
      'minimize',
    );

    await controller.requestClose();
    await tester.pumpAndSettle();
    expect(calls, ['minimize', 'minimize']);
    expect(find.text('记住我的选择'), findsNothing);

    // Rebuild the setting to load the choice saved by the dialog.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: DesktopCloseSetting()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每次询问').last);
    await tester.pumpAndSettle();
    expect(
      (await SharedPreferences.getInstance()).getString(
        DesktopCloseController.preferenceKey,
      ),
      isNull,
    );
  });

  testWidgets('取消不会执行操作，未记住退出会再次询问', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    final key = GlobalKey<NavigatorState>();
    final controller = DesktopCloseController(key, channel: channel);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const Scaffold()),
    );
    controller.requestClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    controller.requestClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出应用'));
    await tester.pumpAndSettle();
    expect(calls, ['quit']);
    controller.requestClose();
    await tester.pumpAndSettle();
    expect(find.text('记住我的选择'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });
}
