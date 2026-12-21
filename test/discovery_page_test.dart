import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _Music extends MusicController {
  _Music() : super(player: _Player()) {
    sources = [
      const MusicSource(
        id: 'demo',
        name: '测试音源',
        version: '1',
        author: '',
        pluginId: 'demo',
      ),
    ];
    recommendationProviders = searchProviders = [
      const PluginProvider(
        id: 'tone',
        name: '测试平台',
        capabilities: ['search', 'discover', 'rank.detail', 'playlist.detail'],
      ),
    ];
    selectedProvider = 'tone';
  }

  final pending = Completer<List<Map<String, dynamic>>>();
  int discoveryRequests = 0;
  final rankRequests = <String?>[];

  @override
  Future<List<Map<String, dynamic>>> discover(String providerId) {
    discoveryRequests++;
    return pending.future;
  }

  @override
  Future<(List<Song>, String?)> rankSongs(
    PlaylistEntry rank, {
    String? cursor,
  }) async {
    expect(rank.id, 'chart');
    expect(rank.sourceId, 'demo');
    rankRequests.add(cursor);
    return cursor == null
        ? (
            [const Song(id: '1', title: '榜单第一首', artist: '歌手', source: 'tone')],
            '2',
          )
        : (
            [const Song(id: '2', title: '榜单第二首', artist: '歌手', source: 'tone')],
            null,
          );
  }
}

Map<String, dynamic> _item(String kind, String id, String title) => {
  'kind': kind,
  'id': id,
  'title': title,
  'provider': 'tone',
};

Map<String, dynamic> _group(
  String id,
  String title,
  List<Map<String, dynamic>> children,
) => {'id': id, 'title': title, 'children': children};

void main() {
  for (final (width, type) in [
    (320.0, DeviceType.mobile),
    (768.0, DeviceType.pad),
    (1280.0, DeviceType.pc),
  ]) {
    testWidgets('发现页在 $width 显示骨架、插件分类和榜单分页', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final music = _Music();
      addTearDown(music.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: 'test',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Recommendations(
                music: music,
                wideLayout: type != DeviceType.mobile,
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('discovery_playlist_skeleton_cover')),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      music.pending.complete([
        _group('p', '插件歌单区域', [
          _group('hot', '热门', [_item('playlist', 'p1', '热门歌单')]),
          _group('new', '最新', [
            _group('nested', '精选', [_item('playlist', 'p2', '最新歌单')]),
          ]),
        ]),
        _group('r', '插件排行区域', [_item('rank', 'chart', '自定义榜单')]),
        _group('s', '插件歌曲区域', [_item('song', 'song', '推荐单曲')]),
      ]);
      await tester.pumpAndSettle();
      expect(music.discoveryRequests, 1);
      expect(
        find.byKey(const ValueKey('discovery_playlist_skeleton_cover')),
        findsNothing,
      );
      expect(find.text('热门歌单'), findsOneWidget);
      expect(find.text('最新歌单'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, '最新'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, '精选'), findsOneWidget);
      expect(find.text('最新歌单'), findsOneWidget);
      expect(find.text('热门歌单'), findsNothing);
      expect(music.discoveryRequests, 1);
      expect(music.rankRequests, isEmpty);
      await tester.ensureVisible(find.text('自定义榜单'));
      await tester.tap(find.text('自定义榜单'));
      await tester.pumpAndSettle();
      expect(find.text('榜单详情'), findsOneWidget);
      expect(find.text('榜单第一首'), findsOneWidget);
      expect(find.text('收藏歌单'), findsNothing);
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(music.rankRequests, [null, '2']);
      expect(find.text('榜单第二首'), findsOneWidget);
      expect(find.text('加载更多'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
