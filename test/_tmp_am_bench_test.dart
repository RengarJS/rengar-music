import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/lyrics.dart';
import 'package:rengar_music/core/plugin_engine.dart';
import 'package:rengar_music/core/plugin_runtime.dart';

import 'plugin_browser.dart';

void main() {
  useBrowserPlugins();

  test('Apple Music live benchmark and T2S karaoke lyrics check', () async {
    PluginEngine.clearIdleState();
    addTearDown(PluginEngine.clearIdleState);

    final adapter = File('../plugins/ceru-v3.js').readAsStringSync();
    final source = File(
      '/Users/ashuicoder/Downloads/cr3-music-source-paid-1798162532984.js',
    ).readAsStringSync();
    final bound = PluginEngine.bind(adapter, source);
    const runtime = PluginRuntime();

    final create = PluginEngine.createWebView;
    var opens = 0;
    PluginEngine.createWebView = () {
      opens++;
      return create();
    };
    addTearDown(() => PluginEngine.createWebView = create);

    // 1. Cold concurrent song + playlist search (mirrors MusicController.search)
    final t1 = Stopwatch()..start();
    final cold = await Future.wait([
      runtime.search(
        script: bound,
        providerId: 'am',
        type: 'song',
        query: '周杰伦',
      ),
      runtime.search(
        script: bound,
        providerId: 'am',
        type: 'playlist',
        query: '周杰伦',
      ),
    ]);
    t1.stop();
    final coldOpens = opens;
    final coldSongs = cold[0]['items'] as List;
    final coldPlaylists = cold[1]['items'] as List;
    // ignore: avoid_print
    print(
      '[BENCH] Cold concurrent (song+playlist): ${t1.elapsedMilliseconds} ms '
      '| songs=${coldSongs.length} playlists=${coldPlaylists.length} opens=$coldOpens',
    );
    expect(coldSongs, isNotEmpty);

    // 2. Warm concurrent song + playlist search (different query)
    final t2 = Stopwatch()..start();
    final warm = await Future.wait([
      runtime.search(
        script: bound,
        providerId: 'am',
        type: 'song',
        query: '陈奕迅 浮夸',
      ),
      runtime.search(
        script: bound,
        providerId: 'am',
        type: 'playlist',
        query: '陈奕迅',
      ),
    ]);
    t2.stop();
    final warmSongs = warm[0]['items'] as List;
    final warmPlaylists = warm[1]['items'] as List;
    // ignore: avoid_print
    print(
      '[BENCH] Warm concurrent (song+playlist): ${t2.elapsedMilliseconds} ms '
      '| songs=${warmSongs.length} playlists=${warmPlaylists.length} opens=$opens',
    );
    expect(warmSongs, isNotEmpty);
    expect(opens, coldOpens);

    // 3. Warm single song search (page 2 pagination)
    final t3 = Stopwatch()..start();
    final page2 = await runtime.search(
      script: bound,
      providerId: 'am',
      type: 'song',
      query: '周杰伦',
      cursor: cold[0]['nextCursor'] as String?,
    );
    t3.stop();
    // ignore: avoid_print
    print(
      '[BENCH] Warm page2 search: ${t3.elapsedMilliseconds} ms '
      '| items=${(page2['items'] as List).length} opens=$opens',
    );
    expect(page2['items'], isNotEmpty);
    expect(opens, coldOpens);

    // 4. Warm lyrics on a Cantonese/Taiwanese song that Apple Music serves in Traditional Chinese
    final targetSong = warmSongs.first as Map<String, dynamic>;
    final t4 = Stopwatch()..start();
    final lyr = await runtime.lyrics(
      script: bound,
      providerId: 'am',
      id: targetSong['id'] as String,
      identifiers: (targetSong['identifiers'] as Map?)?.cast<String, String>(),
    );
    t4.stop();
    final parsed = parsePluginLyrics(lyr);
    final timedCount = parsed.whereType<TimedLyricLine>().length;
    final sampleLines = parsed.take(6).map((l) => l.content).toList();
    // ignore: avoid_print
    print(
      '[BENCH] Warm lyrics (${targetSong['title']}): ${t4.elapsedMilliseconds} ms '
      '| lines=${parsed.length} timed=$timedCount opens=$opens',
    );
    // ignore: avoid_print
    print('[LYRICS SAMPLE] ${sampleLines.join(' / ')}');
    expect(parsed, isNotEmpty);
    expect(timedCount, greaterThan(0));

    // Also test a Japanese song (e.g. Yoasobi) to ensure Japanese kana/kanji stay intact
    final t5 = Stopwatch()..start();
    final jpSearch = await runtime.search(
      script: bound,
      providerId: 'am',
      type: 'song',
      query: 'YOASOBI アイドル',
    );
    t5.stop();
    final jpSong = (jpSearch['items'] as List).first as Map<String, dynamic>;
    final jpLyr = await runtime.lyrics(
      script: bound,
      providerId: 'am',
      id: jpSong['id'] as String,
      identifiers: (jpSong['identifiers'] as Map?)?.cast<String, String>(),
    );
    final jpParsed = parsePluginLyrics(jpLyr);
    // ignore: avoid_print
    print(
      '[BENCH] Warm single search (JP): ${t5.elapsedMilliseconds} ms '
      '| JP lyrics lines=${jpParsed.length} sample=${jpParsed.take(4).map((l) => l.content).join(' / ')}',
    );
    expect(opens, coldOpens);
  });
}
