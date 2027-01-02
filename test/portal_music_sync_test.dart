import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/portal_music_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _CompletedPlayer extends _FakePlayer {
  @override
  ProcessingState get processingState => ProcessingState.completed;

  @override
  Future<void> seek(Duration? position, {int? index}) async {}

  @override
  Future<void> play() async {}
}

class _RecordingApi extends PortalMusicApi {
  int records = 0;
  int historyLoads = 0;

  @override
  Future<PortalLibrarySummary> fetchSummary() async =>
      const PortalLibrarySummary(
        playlists: [],
        recentPlays: [],
        playCounts: [],
      );

  @override
  Future<void> recordPlay(
    Song track, {
    bool recordRecent = true,
    bool incrementCount = true,
  }) async {
    records++;
  }

  @override
  Future<List<Song>> listRecentPlays({int limit = 100}) async {
    historyLoads++;
    return [];
  }

  @override
  Future<List<SongPlayCount>> listPlayRanking({int limit = 200}) async {
    historyLoads++;
    return [];
  }
}

class _OriginApi extends PortalMusicApi {
  @override
  Future<PortalLibrarySummary> fetchSummary() async =>
      const PortalLibrarySummary(
        playlists: [],
        recentPlays: [
          Song(
            id: '1',
            title: 'A',
            artist: 'X',
            source: 'tx',
            sourceId: 'missing',
          ),
          Song(id: '2', title: 'B', artist: 'X', source: 'tx'),
          Song(
            id: '3',
            title: 'C',
            artist: 'X',
            source: 'tx',
            sourceId: 'remote-instance',
            sourcePluginId: 'installed-plugin',
          ),
        ],
        playCounts: [],
      );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
  });

  tearDown(() {
    Portal.resetForTest();
  });

  test('云端歌曲保留未知来源，同一插件的其他实例可以重新绑定', () async {
    final music =
        MusicController(player: _FakePlayer(), portalApi: _OriginApi())
          ..sources = const [
            MusicSource(
              id: 'installed',
              pluginId: 'installed-plugin',
              name: 'installed',
              version: '1',
              author: '',
              platforms: [
                PluginProvider(
                  id: 'tx',
                  name: 'QQ',
                  capabilities: ['music.resolve'],
                ),
              ],
            ),
          ];
    addTearDown(music.dispose);
    await Portal.acceptLogin({
      'id': 1,
      'email': 'u@example.com',
      'token': 'token',
    });
    await music.syncCloudData(force: true);
    expect(music.recentPlays.map((song) => song.sourceId), [
      'missing',
      null,
      'installed',
    ]);
  });

  test('未登录播放不记录历史或统计，登录后才开始记录', () async {
    final api = _RecordingApi();
    final music = MusicController(player: _CompletedPlayer(), portalApi: api)
      ..current = const Song(
        id: '1',
        title: 'Song',
        artist: 'Artist',
        source: 'test',
      );
    addTearDown(music.dispose);

    await music.togglePlayback();
    await music.loadRecentPlays(force: true);
    await music.loadPlayCounts(force: true);
    expect(api.records, 0);
    expect(api.historyLoads, 0);
    expect(music.recentPlays, isEmpty);
    expect(music.playRanking, isEmpty);

    await Portal.acceptLogin({
      'id': 1,
      'email': 'u@example.com',
      'token': 'token',
    });
    await music.syncCloudData();
    expect(api.records, 0);
    await music.togglePlayback();
    expect(api.records, 1);
    expect(music.playRanking.single.count, 1);

    await Portal.logout(remote: false);
    await music.togglePlayback();
    expect(api.records, 1);
    expect(music.recentPlays, isEmpty);
    expect(music.playRanking, isEmpty);
  });

  test('未登录仅保留本地歌曲与本地搜索历史，登录后同步并读写云端歌单/播放记录，退出后清空云端状态', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    final playlists = <Map<String, dynamic>>[
      {
        'id': 1,
        'kind': 'favorites',
        'name': '我喜欢的音乐',
        'sortOrder': 0,
        'trackCount': 0,
        'tracks': <Map<String, dynamic>>[],
        'createdAt': '2026-12-31T00:00:00Z',
        'updatedAt': '2026-12-31T00:00:00Z',
      },
    ];
    final recentPlays = <Map<String, dynamic>>[];
    final playCounts = <Map<String, dynamic>>[];
    var nextId = 2;
    List<int>? lastReorder;
    String? lastCategory;

    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      final body = raw.trim().isEmpty
          ? <String, dynamic>{}
          : jsonDecode(raw) as Map<String, dynamic>;
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      if (auth != 'Bearer valid-tok') {
        request.response.statusCode = 401;
        request.response.add(
          utf8.encode('{"code":"401","message":"unauthorized","data":null}'),
        );
        await request.response.close();
        return;
      }

      Object? data;
      switch (request.uri.path) {
        case '/portal/auth/logout':
          data = true;
        case '/portal/library/summary':
          data = {
            'playlists': playlists,
            'recentPlays': recentPlays,
            'playCounts': playCounts,
          };
        case '/portal/playlists/create':
          final pl = <String, dynamic>{
            'id': nextId++,
            'kind': 'custom',
            'name': body['name'],
            'sortOrder': playlists.length,
            'trackCount': body['initialTrack'] == null ? 0 : 1,
            'tracks': body['initialTrack'] == null
                ? <Map<String, dynamic>>[]
                : [Map<String, dynamic>.from(body['initialTrack'] as Map)],
            'createdAt': '2026-12-31T00:00:00Z',
            'updatedAt': '2026-12-31T00:00:00Z',
          };
          playlists.add(pl);
          data = pl;
        case '/portal/playlists/collect':
          final p = Map<String, dynamic>.from(body['playlist'] as Map);
          final pl = <String, dynamic>{
            'id': nextId++,
            'kind': 'collected',
            'name': p['title'],
            'sortOrder': playlists.length,
            'trackCount': p['trackCount'] ?? 0,
            'originKey': '${p['provider']}:${p['id']}',
            'remotePlaylist': p,
            'tracks': <Map<String, dynamic>>[],
            'createdAt': '2026-12-31T00:00:00Z',
            'updatedAt': '2026-12-31T00:00:00Z',
          };
          playlists.add(pl);
          data = pl;
        case '/portal/playlists/update':
          final id = (body['id'] as num).toInt();
          final pl = playlists.firstWhere((item) => item['id'] == id);
          if (body['name'] != null) pl['name'] = body['name'];
          if (body['trackCount'] != null && pl['remotePlaylist'] is Map) {
            (pl['remotePlaylist'] as Map)['trackCount'] = body['trackCount'];
            pl['trackCount'] = body['trackCount'];
          }
          data = pl;
        case '/portal/playlists/delete':
          final id = (body['id'] as num).toInt();
          playlists.removeWhere((item) => item['id'] == id);
          data = true;
        case '/portal/playlists/reorder':
          lastCategory = body['category'] as String?;
          lastReorder = (body['ids'] as List)
              .map((e) => (e as num).toInt())
              .toList();
          playlists.sort(
            (a, b) => lastReorder!
                .indexOf(a['id'] as int)
                .compareTo(lastReorder!.indexOf(b['id'] as int)),
          );
          data = true;
        case '/portal/playlists/tracks/add':
          final pl = body['target'] == 'favorites'
              ? playlists.firstWhere((item) => item['kind'] == 'favorites')
              : playlists.firstWhere(
                  (item) => item['id'] == body['playlistId'],
                );
          final tracks = pl['tracks'] as List;
          tracks.add(Map<String, dynamic>.from(body['track'] as Map));
          data = {
            'playlistId': pl['id'],
            'added': true,
            'trackCount': tracks.length,
          };
        case '/portal/playlists/tracks/remove':
          final pl = body['target'] == 'favorites'
              ? playlists.firstWhere((item) => item['kind'] == 'favorites')
              : playlists.firstWhere(
                  (item) => item['id'] == body['playlistId'],
                );
          final tracks = pl['tracks'] as List;
          tracks.removeWhere(
            (item) =>
                item['provider'] == body['provider'] &&
                item['id'] == body['trackId'],
          );
          data = {
            'playlistId': pl['id'],
            'removed': true,
            'trackCount': tracks.length,
          };
        case '/portal/history/recent/clear':
          recentPlays.clear();
          data = true;
      }

      request.response.statusCode = 200;
      request.response.add(
        utf8.encode(
          jsonEncode({'code': '000000', 'message': 'success', 'data': data}),
        ),
      );
      await request.response.close();
    });

    final client = ApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      tokenProvider: () => Portal.session.value?.token,
      onUnauthorized: () => Portal.logout(remote: false),
    );
    Portal.configureApi(client);

    final music = MusicController(
      player: _FakePlayer(),
      storage: MusicStorage(),
      portalApi: PortalMusicApi(client: () => client),
    );
    addTearDown(music.dispose);

    // 1. Logged out: only local audio playlist exists, cloud mutations require login
    expect(music.localPlaylists.map((p) => p.id), [LocalPlaylist.localId]);
    await expectLater(
      music.createLocalPlaylist('未登录歌单'),
      throwsA(isA<PortalAuthRequiredException>()),
    );
    // Local audio and local search history still work without login
    const localSong = Song(
      id: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.mp3',
      title: 'Local Track',
      artist: '本地歌曲',
      source: 'local',
    );
    expect(await music.addLocalAudio([localSong]), 1);
    expect(music.localPlaylists.single.songs.length, 1);
    await music.addSearchHistory('周杰伦');
    expect(music.searchHistory, ['周杰伦']);

    // 2. Login automatically triggers cloud sync
    await Portal.acceptLogin({
      'id': 1,
      'email': 'u@example.com',
      'token': 'valid-tok',
    });
    await music.syncCloudData(force: true);
    expect(music.localPlaylists.map((p) => p.id), [
      LocalPlaylist.favoritesId,
      LocalPlaylist.localId,
    ]);
    expect(music.searchHistory, ['周杰伦']);

    // 3. Favorites + Custom Playlist + Collect + Reorder + Delete
    const cloudSong = Song(
      id: '186016',
      title: '晴天',
      artist: '周杰伦',
      source: 'wy',
      sourceId: 'src-a',
      sourcePluginId: 'plugin-a',
    );
    await music.addSongToPlaylist(LocalPlaylist.favoritesId, cloudSong);
    // Same song from another device/plugin instance still matches isFavorite
    expect(
      music.isFavorite(
        const Song(
          id: '186016',
          title: '晴天',
          artist: '周杰伦',
          source: 'wy',
          sourceId: 'src-b',
        ),
      ),
      isTrue,
    );
    await music.removeSongFromPlaylist(LocalPlaylist.favoritesId, cloudSong);
    expect(music.isFavorite(cloudSong), isFalse);

    final customId = await music.createLocalPlaylistAndGetId(
      '通勤',
      initialSong: cloudSong,
    );
    await music.renameLocalPlaylist(customId, '通勤精选');
    expect(
      music.cloudPlaylists.firstWhere((p) => p.id == customId).name,
      '通勤精选',
    );

    final remoteEntry = PlaylistEntry.fromPlugin(
      {
        'id': 'pl-1',
        'provider': 'wy',
        'title': '热门歌单',
        'subtitle': '编辑推荐',
        'cover': 'https://example.com/cover.jpg',
      },
      'src-a',
      sourcePluginId: 'plugin-a',
    );
    final collectedId = await music.collectPlaylist(
      remoteEntry,
      trackCount: 15,
    );
    expect(music.collectedPlaylist(remoteEntry)?.id, collectedId);
    await music.updateCollectedPlaylistTrackCount(remoteEntry, 20);
    expect(
      music.collectedPlaylist(remoteEntry)?.remotePlaylist?.trackCount,
      20,
    );

    final customId2 = await music.createLocalPlaylistAndGetId('另一个歌单');
    final collectedId2 = await music.collectPlaylist(
      PlaylistEntry.fromPlugin({
        'id': 'pl-2',
        'provider': 'wy',
        'title': '另一个收藏',
      }, 'src-a'),
    );
    await music.moveLocalPlaylist(collectedId2, PlaylistMove.first);
    expect(lastCategory, 'collected');
    expect(lastReorder, [
      1,
      int.parse(customId),
      int.parse(collectedId2),
      int.parse(customId2),
      int.parse(collectedId),
    ]);
    await music.moveLocalPlaylist(customId2, PlaylistMove.first);
    expect(lastCategory, 'custom');
    expect(lastReorder, [
      1,
      int.parse(customId2),
      int.parse(collectedId2),
      int.parse(customId),
      int.parse(collectedId),
    ]);
    await music.syncCloudData(force: true);
    expect(music.cloudPlaylists.map((p) => p.remoteId), lastReorder);
    expect(
      music.collectedPlaylist(remoteEntry)?.remotePlaylist?.provider,
      'wy',
    );
    expect(
      music.collectedPlaylist(remoteEntry)?.remotePlaylist?.artwork,
      'https://example.com/cover.jpg',
    );
    expect(
      music.collectedPlaylist(remoteEntry)?.remotePlaylist?.subtitle,
      '编辑推荐',
    );

    await music.deleteLocalPlaylist(customId);
    expect(music.cloudPlaylists.any((p) => p.id == customId), isFalse);

    // 4. Search history stays local across login/logout
    await music.addSearchHistory('林俊杰');
    expect(music.searchHistory, ['林俊杰', '周杰伦']);
    await music.removeSearchHistory('周杰伦');
    expect(music.searchHistory, ['林俊杰']);

    // 5. Logout clears cloud data but keeps device-local audio and search history
    await Portal.logout();
    expect(music.cloudPlaylists, isEmpty);
    expect(music.searchHistory, ['林俊杰']);
    await music.clearSearchHistory();
    expect(music.searchHistory, isEmpty);
    expect(music.localPlaylists.map((p) => p.id), [LocalPlaylist.localId]);
    expect(music.localPlaylists.single.songs.length, 1);
  });
}
