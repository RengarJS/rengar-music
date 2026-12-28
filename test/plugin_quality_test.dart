import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoCache extends AudioCache {
  @override
  Future<File> fileFor(List<Object?> identity) async =>
      throw const FileSystemException('Cache unavailable');
}

class _QualityRuntime extends PluginRuntime {
  final Set<String> failedQualities;
  final List<String?> resolvedQualities = [];

  _QualityRuntime({this.failedQualities = const {}});

  @override
  Future<Map<String, dynamic>> resolve({
    required String script,
    required String providerId,
    required String id,
    Map<String, String> identifiers = const {},
    String? quality,
    PluginCancellationToken? cancellationToken,
  }) async {
    resolvedQualities.add(quality);
    if (quality != null && failedQualities.contains(quality)) {
      return {
        'ok': false,
        'error': {'code': 'UNSUPPORTED'},
      };
    }
    return {'ok': true, 'url': 'https://example.org/$id/${quality ?? 'default'}'};
  }
}

class _QualityPlayer extends Fake implements AudioPlayer {
  final Set<String> failedUrlSuffixes;
  final List<String> loadedUrls = [];
  int plays = 0;

  _QualityPlayer({this.failedUrlSuffixes = const {}});

  @override
  Duration get position => Duration.zero;

  @override
  Future<void> stop() async {}

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    final url = (audioSource as UriAudioSource).uri.toString();
    loadedUrls.add(url);
    if (failedUrlSuffixes.any(url.endsWith)) {
      throw Exception('Audio load failed for $url');
    }
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Map<String, Object> manifest(Object qualities) => {
    'apiVersion': 1,
    'id': 'test',
    'name': 'test',
    'version': '1',
    'providers': [
      {
        'id': 'p',
        'name': 'P',
        'capabilities': ['music.resolve'],
        'qualities': qualities,
      },
    ],
  };

  test('插件音质名称随音源保存，不能缺失或重复', () {
    final provider = PluginManifest.fromJson(
      manifest([
        {'id': 'flac', 'name': '平台无损', 'sourceId': 'lossless'},
        {'id': '320k', 'name': '平台高品'},
      ]),
    ).providers.single;
    expect(provider.qualities, ['flac', '320k']);
    final source = MusicSource(
      id: '1',
      name: 'test',
      version: '1',
      author: '',
      pluginId: 'test',
      platforms: [provider],
    );
    expect(
      MusicSource.fromJson(source.toJson()).platforms.single.qualityNames,
      {'flac': '平台无损', '320k': '平台高品'},
    );
    expect(
      MusicSource.fromJson(source.toJson()).platforms.single.qualitySourceIds,
      {'flac': 'lossless'},
    );
    for (final invalid in [null, ' ', 12]) {
      expect(
        () => PluginManifest.fromJson(
          manifest([
            {'id': 'sq', 'name': '无损', 'sourceId': invalid},
          ]),
        ),
        throwsFormatException,
      );
    }
    expect(
      () => PluginManifest.fromJson(manifest(['flac'])),
      throwsFormatException,
    );
    expect(
      () => PluginManifest.fromJson(
        manifest([
          {'id': 'flac'},
        ]),
      ),
      throwsFormatException,
    );
    expect(
      () => PluginManifest.fromJson(
        manifest([
          {'id': 'flac', 'name': 'A'},
          {'id': 'flac', 'name': 'B'},
        ]),
      ),
      throwsFormatException,
    );
  });

  Future<(MusicController, MusicSource, PluginProvider)> createController({
    required _QualityRuntime runtime,
    _QualityPlayer? player,
    Map<String, String> qualitySourceIds = const {},
  }) async {
    final dir = await Directory.systemTemp.createTemp('plugin_quality_test_');
    addTearDown(() => dir.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await File('${dir.path}/plugins/src1.js').create(recursive: true);

    final provider = PluginProvider(
      id: 'tx',
      name: 'QQ音乐',
      capabilities: const ['music.resolve'],
      qualities: const ['128k', '320k', 'flac'],
      qualityNames: const {'128k': '标准', '320k': '高品', 'flac': '无损'},
      qualitySourceIds: qualitySourceIds,
    );
    final source = MusicSource(
      id: 'src1',
      name: '测试音源',
      version: '1.0.0',
      author: 'test',
      pluginId: 'test.plugin',
      qualities: const ['128k', '320k', 'flac'],
      platforms: [provider],
    );
    final music = MusicController(
      player: player ?? _QualityPlayer(),
      runtime: runtime,
      audioCache: _NoCache(),
    );
    addTearDown(music.dispose);
    music.sources = [source];
    await music.selectPlatformQuality(source, provider, 'flac');
    return (music, source, provider);
  }

  test('歌曲本身不包含当前平台音质时静默选择可用音质，不弹出不可用提示且不修改平台默认音质', () async {
    final runtime = _QualityRuntime();
    final (music, source, provider) = await createController(
      runtime: runtime,
      qualitySourceIds: const {'320k': 'hq', 'flac': 'sq'},
    );
    final switches =
        <({String unavailable, String selected, String source})>[];
    final sub = music.qualitySwitches.listen(switches.add);
    addTearDown(sub.cancel);

    const sameOriginSong = Song(
      id: 'song1',
      title: '老歌',
      artist: '歌手',
      source: 'tx',
      sourceId: 'src1',
      qualities: ['128k', '320k'],
    );
    await music.play(sameOriginSong, songs: [sameOriginSong]);
    await Future<void>.delayed(Duration.zero);

    expect(music.playbackError, isNull);
    expect(runtime.resolvedQualities, ['320k']);
    expect(music.currentSongQuality, '320k');
    expect(switches, isEmpty);
    expect(music.qualityForPlatform(source, provider), 'flac');

    const dataSong = Song(
      id: 'song2',
      title: '数据插件老歌',
      artist: '歌手',
      source: 'tx',
      sourceId: 'data_src',
      dataQualities: ['128k', 'hq'],
    );
    await music.play(dataSong, songs: [dataSong]);
    await Future<void>.delayed(Duration.zero);

    expect(music.playbackError, isNull);
    expect(runtime.resolvedQualities, ['320k', '320k']);
    expect(music.currentSongQuality, '320k');
    expect(switches, isEmpty);
    expect(music.qualityForPlatform(source, provider), 'flac');
  });

  test('歌曲不包含当前平台音质但实际播放的音质报错时，回退并提示实际报错音质不可用', () async {
    final runtime = _QualityRuntime(failedQualities: {'320k'});
    final (music, source, provider) = await createController(runtime: runtime);
    final switches =
        <({String unavailable, String selected, String source})>[];
    final sub = music.qualitySwitches.listen(switches.add);
    addTearDown(sub.cancel);

    const song = Song(
      id: 'song3',
      title: '部分音质损坏',
      artist: '歌手',
      source: 'tx',
      sourceId: 'src1',
      qualities: ['128k', '320k'],
    );
    await music.play(song, songs: [song]);
    await Future<void>.delayed(Duration.zero);

    expect(music.playbackError, isNull);
    expect(runtime.resolvedQualities, ['320k', '128k']);
    expect(music.currentSongQuality, '128k');
    expect(switches, [(unavailable: '高品', selected: '标准', source: 'tx')]);
    expect(music.qualityForPlatform(source, provider), 'flac');
  });

  test('歌曲包含当前平台音质但解析或加载报错时，自动降级并提示该音质不可用', () async {
    final resolveFailRuntime = _QualityRuntime(failedQualities: {'flac'});
    final (music1, source1, provider1) = await createController(
      runtime: resolveFailRuntime,
    );
    final switches1 =
        <({String unavailable, String selected, String source})>[];
    final sub1 = music1.qualitySwitches.listen(switches1.add);
    addTearDown(sub1.cancel);

    const song = Song(
      id: 'song4',
      title: '无损解析报错',
      artist: '歌手',
      source: 'tx',
      sourceId: 'src1',
      qualities: ['128k', '320k', 'flac'],
    );
    await music1.play(song, songs: [song]);
    await Future<void>.delayed(Duration.zero);

    expect(music1.playbackError, isNull);
    expect(resolveFailRuntime.resolvedQualities, ['flac', '320k']);
    expect(music1.currentSongQuality, '320k');
    expect(switches1, [(unavailable: '无损', selected: '高品', source: 'tx')]);
    expect(music1.qualityForPlatform(source1, provider1), '320k');

    final loadFailRuntime = _QualityRuntime();
    final loadFailPlayer = _QualityPlayer(failedUrlSuffixes: {'/flac'});
    final (music2, source2, provider2) = await createController(
      runtime: loadFailRuntime,
      player: loadFailPlayer,
    );
    final switches2 =
        <({String unavailable, String selected, String source})>[];
    final sub2 = music2.qualitySwitches.listen(switches2.add);
    addTearDown(sub2.cancel);

    await music2.play(song, songs: [song]);
    await Future<void>.delayed(Duration.zero);

    expect(music2.playbackError, isNull);
    expect(loadFailRuntime.resolvedQualities, ['flac', '320k']);
    expect(music2.currentSongQuality, '320k');
    expect(switches2, [(unavailable: '无损', selected: '高品', source: 'tx')]);
    expect(music2.qualityForPlatform(source2, provider2), '320k');
  });
}
