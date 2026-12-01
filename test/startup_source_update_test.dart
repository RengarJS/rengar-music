import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const source = MusicSource(
  id: 'current',
  name: '当前音源',
  version: '1.0.0',
  author: '',
  pluginId: 'test.plugin',
);
const otherSource = MusicSource(
  id: 'other',
  name: '其他音源',
  version: '1.0.0',
  author: '',
  pluginId: 'other.plugin',
);
const updatedScript = '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"当前音源","version":"2.0.0","provides":{"providers":[{"id":"test","name":"测试平台","protocols":["music.search@1"]}]}};
exports.activate = async ctx => {};
''';

class StartupUpdateController extends MusicController {
  final initialization = Completer<void>();
  final checked = <String>[];
  bool hasUpdate = true;
  bool failCheck = false;
  bool applied = false;
  bool withSource = true;

  @override
  Future<void> initialize() async {
    await initialization.future;
    if (withSource) sources = [source, otherSource];
    notifyListeners();
  }

  @override
  Future<SourceUpdateResult> updateSource(
    MusicSource source, {
    required Future<bool> Function(CeruManifest manifest) confirm,
  }) async {
    checked.add(source.id);
    if (failCheck) throw const FormatException('检查失败');
    if (!hasUpdate) return SourceUpdateResult.upToDate;
    if (!await confirm(CeruManifest.parse(updatedScript))) {
      return SourceUpdateResult.cancelled;
    }
    applied = true;
    return SourceUpdateResult.updated;
  }
}

void main() {
  for (final accept in [false, true]) {
    testWidgets('启动检查当前音源后用户${accept ? '同意' : '取消'}更新', (tester) async {
      SharedPreferences.setMockInitialValues({
        UsageStatementGate.preferenceKey: true,
      });
      final controller = StartupUpdateController();
      await tester.pumpWidget(RengarApp(controller: controller));
      await tester.pumpAndSettle();
      expect(controller.checked, isEmpty);
      controller.initialization.complete();
      await tester.pumpAndSettle();
      expect(controller.checked, ['current']);
      expect(find.text('发现音源更新'), findsOneWidget);
      expect(find.textContaining('当前版本：1.0.0'), findsOneWidget);
      expect(find.textContaining('新版本：2.0.0'), findsOneWidget);
      expect(controller.applied, isFalse);
      await tester.tap(find.text(accept ? '继续更新' : '取消'));
      await tester.pumpAndSettle();
      expect(controller.applied, accept);
      expect(find.text('发现音源更新'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  }

  for (final state in ['没有音源', '没有更新', '检查失败']) {
    testWidgets('启动时$state不会显示更新提示', (tester) async {
      SharedPreferences.setMockInitialValues({
        UsageStatementGate.preferenceKey: true,
      });
      final controller = StartupUpdateController()
        ..withSource = state != '没有音源'
        ..hasUpdate = state != '没有更新'
        ..failCheck = state == '检查失败';
      controller.initialization.complete();
      await tester.pumpWidget(RengarApp(controller: controller));
      await tester.pumpAndSettle();
      expect(controller.checked, state == '没有音源' ? isEmpty : ['current']);
      expect(find.text('发现音源更新'), findsNothing);
      expect(find.text('检查失败'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  }
}
