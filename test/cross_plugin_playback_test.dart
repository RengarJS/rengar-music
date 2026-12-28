import 'plugin_browser.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoCache extends AudioCache {
  @override
  Future<File> fileFor(List<Object?> identity) async =>
      throw const FileSystemException('Cache unavailable');
}

class _Player extends Fake implements AudioPlayer {
  final loadedUrls = <String>[];
  int plays = 0;

  @override
  Duration get position => Duration.zero;

  @override
  bool get playing => plays > 0;

  @override
  Future<void> stop() async {}

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    if (audioSource is UriAudioSource) {
      loadedUrls.add(audioSource.uri.toString());
    }
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> dispose() async {}
}

void main() {
  useBrowserPlugins();
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('cross_plugin_playback_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => dir.path);
  });

  tearDown(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> importScript(MusicController music, String script) async {
    final result = await music.importSource(
      fileBytes: utf8.encode(script),
      confirm: (_, _) async => true,
    );
    expect(result, SourceImportResult.imported);
  }

  test('旧插件删除后，使用现有支持同平台的插件直接播放、加载歌词、选音质并保持收藏状态', () async {
    final player = _Player();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.b',
    name: '插件 B',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'music.resolve', 'lyrics.get'],
      qualities: [
        { id: '128k', name: '标准' },
        { id: '320k', name: '高品' },
        { id: 'flac', name: '无损' }
      ]
    }]
  },
  search() { return { items: [] }; },
  resolve(ctx, p) {
    return { url: 'https://example.org/b/' + p.provider + '/' + p.id + '/' + (p.quality ?? 'none') };
  },
  lyrics(ctx, p) {
    return { lines: [{ startTimeMs: 0, text: 'B歌词-' + p.id }] };
  }
}
''');

    const song = Song(
      id: 'tx_001',
      title: '晴天',
      artist: '周杰伦',
      source: 'tx',
      sourceId: 'deleted_plugin_a',
      sourcePluginId: 'plugin.a',
      qualities: ['legacy_only_quality'],
    );
    await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);

    expect(music.canResolveSong(song), isTrue);
    expect(music.canPlaySong(song), isTrue);
    expect(music.canDownloadSong(song), isTrue);
    expect(
      music.downloadQualitiesForSong(song).qualities,
      ['128k', '320k', 'flac'],
    );

    await music.play(song, songs: [song]);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(music.playbackError, isNull);
    expect(player.loadedUrls, ['https://example.org/b/tx/tx_001/320k']);
    expect(music.isFavorite(music.current!), isTrue);
    expect(music.currentSongQualities, ['128k', '320k', 'flac']);
    expect(music.currentSongQuality, '320k');
    expect(music.qualityName(music.current!, '320k'), '高品');
    expect(music.lyrics.single.content, 'B歌词-tx_001');
  });

  test('重装或恢复备份后按 sourcePluginId 优先匹配原插件并保留音质与多标识', () async {
    final player = _Player();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.a',
    name: '插件 A',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'music.resolve'],
      qualities: [
        { id: 'hq', name: '高清' },
        { id: 'sq', name: '无损' }
      ]
    }]
  },
  search() { return { items: [] }; },
  resolve(ctx, p) {
    return { url: 'https://example.org/a/' + p.identifiers.songMid + '/' + p.quality };
  }
}
''');
    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.b',
    name: '插件 B',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'music.resolve'],
      qualities: [{ id: '320k', name: '高品' }]
    }]
  },
  search() { return { items: [] }; },
  resolve() { return { url: 'https://example.org/b/wrong' }; }
}
''');
    // 选中插件 B，但歌曲记录了原插件 A 的 pluginId
    await music.selectSource(
      music.sources.singleWhere((s) => s.pluginId == 'plugin.b'),
    );
    expect(music.selectedSource?.pluginId, 'plugin.b');

    const song = Song(
      id: '001',
      title: '稻香',
      artist: '周杰伦',
      source: 'tx',
      sourceId: 'old_device_source_id',
      sourcePluginId: 'plugin.a',
      identifiers: {'songMid': 'mid_001'},
      qualities: ['hq'],
    );

    await music.play(song, songs: [song]);
    expect(music.playbackError, isNull);
    expect(player.loadedUrls, ['https://example.org/a/mid_001/hq']);
    expect(music.currentSongQualities, ['hq']);
  });

  test('原插件解析失败时自动回退到另一个同平台已启用插件，并支持后续切换音质', () async {
    final player = _Player();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'community.catalog',
    name: '官方数据',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'lyrics.get']
    }]
  },
  search() { return { items: [] }; },
  lyrics() { return { lines: [{ startTimeMs: 0, text: '官方歌词' }] }; }
}
''');
    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.broken',
    name: '失效插件',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['music.resolve'],
      qualities: [{ id: '128k', name: '标准' }]
    }]
  },
  resolve() { return { error: { code: 'NOT_FOUND' } }; }
}
''');
    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.backup',
    name: '备用纯播放插件',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['music.resolve'],
      qualities: [
        { id: '128k', name: '标准' },
        { id: 'flac', name: '无损' }
      ]
    }]
  },
  resolve(ctx, p) {
    return { url: 'https://example.org/backup/' + p.id + '/' + p.quality };
  }
}
''');

    final broken = music.sources.singleWhere(
      (s) => s.pluginId == 'plugin.broken',
    );
    final song = Song(
      id: 'song_1',
      title: '夜曲',
      artist: '周杰伦',
      source: 'tx',
      sourceId: broken.id,
      sourcePluginId: broken.pluginId,
      qualities: ['128k'],
    );

    await music.play(song, songs: [song]);
    expect(music.playbackError, isNull);
    expect(player.loadedUrls, ['https://example.org/backup/song_1/flac']);
    expect(music.currentSongQualities, ['128k', 'flac']);
    expect(music.qualityName(music.current!, 'flac'), '无损');

    await music.selectSongQuality('128k');
    expect(player.loadedUrls.last, 'https://example.org/backup/song_1/128k');
  });

  test('同平台新插件直接解析旧 ID 失败时，在同平台搜索匹配新 ID 并播放', () async {
    final player = _Player();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.new',
    name: '新插件',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'music.resolve']
    }]
  },
  search(ctx, p) {
    return {
      items: [{
        id: 'new_tx_mid',
        provider: 'tx',
        title: '晴天',
        artists: ['周杰伦']
      }]
    };
  },
  resolve(ctx, p) {
    if (p.id !== 'new_tx_mid') return { error: { code: 'NOT_FOUND' } };
    return { url: 'https://example.org/new/' + p.id };
  }
}
''');

    const song = Song(
      id: 'legacy_numeric_id',
      title: '晴天',
      artist: '周杰伦',
      source: 'tx',
      sourceId: 'removed_plugin',
    );

    await music.play(song, songs: [song]);
    expect(music.playbackError, isNull);
    expect(player.loadedUrls, ['https://example.org/new/new_tx_mid']);
    expect(music.current?.id, 'new_tx_mid');
  });

  test('旧插件平台不受现有插件支持时，支持通过官方数据插件与功能插件跨平台匹配播放', () async {
    final player = _Player();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'community.catalog',
    name: '官方数据',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'lyrics.get']
    }]
  },
  search(ctx, p) {
    return {
      items: [{
        id: 'tx_7lx',
        provider: 'tx',
        title: '千里之外',
        subtitle: '周杰伦 / 费玉清',
        qualities: ['flac']
      }]
    };
  },
  lyrics(ctx, p) {
    return { lines: [{ startTimeMs: 0, text: '官方歌词-' + p.id }] };
  }
}
''');
    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.partial',
    name: '纯播放插件',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['music.resolve'],
      qualities: [{ id: 'sq', name: '无损', sourceId: 'flac' }]
    }]
  },
  resolve(ctx, p) {
    return { url: 'https://example.org/partial/' + p.id + '/' + p.quality };
  }
}
''');

    const song = Song(
      id: 'wy_123',
      title: '千里之外',
      artist: '周杰伦、费玉清',
      source: 'wy',
      sourceId: 'old_wy_plugin',
    );

    expect(music.canResolveSong(song), isFalse);
    expect(music.canDownloadSong(song), isFalse);
    expect(music.canPlaySong(song), isTrue);

    await music.play(song, songs: [song]);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(music.playbackError, isNull);
    expect(player.loadedUrls, ['https://example.org/partial/tx_7lx/sq']);
    expect(music.current?.source, 'tx');
    expect(music.current?.id, 'tx_7lx');
    expect(music.lyrics.single.content, '官方歌词-tx_7lx');
  });

  test('无可用播放插件或跨平台未找到匹配歌曲时保持明确提示', () async {
    final player = _Player();
    final music = MusicController(player: player, audioCache: _NoCache());
    addTearDown(music.dispose);

    const song = Song(
      id: 'wy_999',
      title: '不存在的歌',
      artist: '未知歌手',
      source: 'wy',
      sourceId: 'old_plugin',
    );
    expect(music.canPlaySong(song), isFalse);

    await importScript(music, '''
export default {
  manifest: {
    apiVersion: 1,
    id: 'plugin.empty',
    name: '无结果插件',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['search', 'music.resolve']
    }]
  },
  search() { return { items: [] }; },
  resolve() { return { url: 'https://example.org/unused' }; }
}
''');

    expect(music.canPlaySong(song), isTrue);
    await music.play(song, songs: [song]);
    expect(player.loadedUrls, isEmpty);
    expect(music.playbackError, '当前音源无法播放这首歌曲');
  });
}
