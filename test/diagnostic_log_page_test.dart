import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/features/diagnostic_log_page.dart';

class FakeLog extends DiagnosticLog {
  String value = '';
  @override
  Future<String> read() async => value;
}

void main() {
  for (final size in [
    const Size(320, 640),
    const Size(768, 1024),
    const Size(1400, 900),
  ]) {
    testWidgets('刷新日志并适配 ${size.width} 宽度', (tester) async {
      final log = FakeLog();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: ProviderScope(
            child: Scaffold(body: DiagnosticLogPage(log: log)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂无日志'), findsOneWidget);
      log.value = '[2026-12-09T08:07:06.123] 播放错误\n测试错误\n\n';
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(find.text('播放错误'), findsOneWidget);
      expect(find.text('2026-12-09 08:07:06'), findsOneWidget);
      expect(find.text('测试错误'), findsNothing);
      await tester.ensureVisible(find.text('播放错误'));
      await tester.tap(find.text('播放错误'));
      await tester.pumpAndSettle();
      expect(find.text('测试错误'), findsOneWidget);
      await tester.tap(find.text('播放错误'));
      await tester.pumpAndSettle();
      expect(find.text('测试错误'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('最新日志排在首位，复制首条保留原始时间和详情', (tester) async {
    final log = FakeLog()
      ..value =
          '[2026-12-09T08:07:06.123] 播放错误\n第一条详情\n\n'
          '[2026-12-09T08:08:09.456] 应用错误\n第二条详情\n\n';
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final notifications = GlobalNotificationController();
    addTearDown(notifications.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: GlobalNotifications(
          controller: notifications,
          child: ProviderScope(
            child: Scaffold(body: DiagnosticLogPage(log: log)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('复制此条日志'), findsNWidgets(2));
    await tester.ensureVisible(find.byTooltip('复制此条日志').first);
    await tester.tap(find.byTooltip('复制此条日志').first);
    await tester.pump();
    expect(copied, '[2026-12-09T08:08:09.456] 应用错误\n第二条详情');
    expect(find.text('第二条详情'), findsNothing);
    expect(notifications.message, '日志已复制');
    expect(tester.takeException(), isNull);
  });
}
