import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:rengar_music/core/music.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PlaylistRuntime extends CeruRuntime {
  final calls = <String?>[];
  bool fail = false;
  Completer<Map<String, dynamic>>? pending;
  @override
  Future<Map<String, dynamic>> searchPage({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) async => {'items': []};
  @override
  Future<Map<String, dynamic>> searchPlaylists({
    required String script,
    required String providerId,
    required String query,
    String? cursor,
  }) async {
    calls.add(cursor);
    if (cursor == null) {
      return {
        'items': [item(query)],
        'nextCursor': 'opaque',
        'totalEstimate': 40,
      };
    }
    if (pending != null) return pending!.future;
    if (fail) throw Exception('offline');
    return {
      'items': [item('第二页')],
    };
  }

  Map<String, dynamic> item(String title) => {
    'title': title,
    'ref': {'id': title, 'providerId': 'fixture'},
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('歌单游标翻页、错误重试和旧搜索结果隔离', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('playlist-paging-');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/sources').create();
    await File('${dir.path}/sources/s.js').writeAsString('''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"fixture.plugin","name":"fixture","provides":{"providers":[{"id":"fixture","name":"fixture","protocols":["music.search@1"]}]}};
exports.activate = async ctx => {};
''');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final runtime = PlaylistRuntime();
    final music = MusicController(runtime: runtime)
      ..sources = [
        const MusicSource(
          id: 's',
          name: '音源',
          version: '',
          author: '',
          pluginId: 'fixture.plugin',
        ),
      ];
    addTearDown(music.dispose);
    await music.search('旧');
    expect(music.playlistSearchPageEstimate, 2);
    runtime.fail = true;
    await music.loadMorePlaylistSearch();
    expect(music.playlistSearchMoreError, isNotNull);
    expect(music.playlistSearchNextCursor, 'opaque');
    runtime.fail = false;
    await music.loadMorePlaylistSearch();
    expect(music.playlistResults.map((e) => e.title), ['旧', '第二页']);
    expect(runtime.calls, [null, 'opaque', 'opaque']);
    await music.search('新');
    expect(music.playlistResults.single.title, '新');
    runtime.pending = Completer();
    final oldRequest = music.loadMorePlaylistSearch();
    await music.search('更新');
    runtime.pending!.complete({
      'items': [runtime.item('过期')],
    });
    await oldRequest;
    expect(music.playlistResults.single.title, '更新');
    expect(music.loadingMorePlaylistSearch, isFalse);
  });
}
