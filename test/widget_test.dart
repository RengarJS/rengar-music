import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SearchTestController extends MusicController {
  final searches = <(String, String?)>[];

  @override
  Future<void> initialize() async {
    sources = [
      const MusicSource(
        id: 'test',
        name: '测试音源',
        version: '',
        author: '',
        pluginId: 'test',
      ),
    ];
    searchProviders = [
      const CeruProvider(id: 'tx', name: 'QQ音乐', protocols: ['music.search@1']),
      const CeruProvider(
        id: 'wy',
        name: '网易云音乐',
        protocols: ['music.search@1'],
      ),
    ];
    selectedProvider = 'tx';
    notifyListeners();
  }

  @override
  Future<void> search(String keyword) async {
    searches.add((keyword, selectedProvider));
    hasSearched = true;
    notifyListeners();
  }
}

void main() {
  testWidgets('平台图标资源可加载，QQ 和网易云保留多色图层', (tester) async {
    await tester.runAsync(() async {
      for (final id in ['tx', 'wy', 'kg', 'kw', 'mg', 'qs']) {
        final bytes = await rootBundle.load('assets/platform_icons/$id.png');
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 192);
        expect(frame.image.height, 192);
        if (id == 'tx' || id == 'wy') {
          final pixels = (await frame.image.toByteData())!.buffer.asUint8List();
          final counts = <int, int>{};
          for (var i = 0; i < pixels.length; i += 4) {
            if (pixels[i + 3] < 240) continue;
            final color = pixels[i] << 16 | pixels[i + 1] << 8 | pixels[i + 2];
            counts[color] = (counts[color] ?? 0) + 1;
          }
          expect(
            counts.values.where((count) => count > 100).length,
            greaterThanOrEqualTo(2),
          );
        }
        frame.image.dispose();
        codec.dispose();
      }
    });
  });

  testWidgets('三个主页面可直接输入搜索并切换平台', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = SearchTestController();
    await tester.pumpWidget(RengarApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网易云音乐').last);
    await tester.pumpAndSettle();
    expect(controller.selectedProvider, 'wy');

    for (final tab in ['推荐', '歌单', '我的']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '$tab歌曲');
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      expect(find.text('允许插件联网搜索？'), findsNothing);
      expect(find.text('搜索音乐'), findsOneWidget);
      expect(controller.searches.last, ('$tab歌曲', 'wy'));
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    expect(find.text('音源管理'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsOneWidget);
    await tester.tap(find.text('音源管理'));
    await tester.pumpAndSettle();
    expect(find.text('导入本地音源'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('未导入音源时搜索给出引导', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RengarApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '测试歌曲');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('请先导入澜音插件'), findsOneWidget);
    await tester.tap(find.text('前往音源'));
    await tester.pumpAndSettle();
    expect(find.text('导入本地音源'), findsOneWidget);
  });

  testWidgets('窄屏下三个页面的搜索栏可正常显示', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final controller = SearchTestController();
    await tester.pumpWidget(RengarApp(controller: controller));
    await tester.pumpAndSettle();
    for (final tab in ['推荐', '歌单', '我的']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
