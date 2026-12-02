import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';

import 'widget_test.dart' show SearchTestController;

class LoadingQualityController extends SearchTestController {
  String? quality = '320k';
  final loading = Completer<void>();

  @override
  String? get currentSongQuality => quality;
  @override
  List<String> get currentSongQualities =>
      quality == null ? [] : ['128k', '320k', 'flac'];
  @override
  Future<void> selectSongQuality(String value) async {
    quality = null;
    resolvingSong = current;
    notifyListeners();
    await loading.future;
    quality = value;
    resolvingSong = null;
    notifyListeners();
  }
}

void main() {
  testWidgets('关闭音质菜单后再加载新音质', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final music = LoadingQualityController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MusicMiniPlayer(music: music)),
        ),
      ),
    );
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('flac'));
    await tester.pump();
    expect(music.resolvingSong, isNull);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(music.resolvingSong, isNotNull);
    music.loading.complete();
    await tester.pumpAndSettle();
    expect(music.quality, 'flac');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
    semantics.dispose();
  });
}
