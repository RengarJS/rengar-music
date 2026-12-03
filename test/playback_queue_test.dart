import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:amlv/amlv.dart' show LyricLine;
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/recommendations.dart' show Artwork;
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_test.dart' show FakePlayer, UnavailableAudioCache;

Song song(String id) => Song(
  id: id,
  title: '歌曲$id',
  artist: '歌手',
  source: 'test',
  sourceId: 'plugin',
  url: 'https://example.com/$id.mp3',
);

final onlinePlaylist = PlaylistEntry.fromCeru({
  'ref': {'id': 'list', 'providerId': 'test'},
  'title': '在线歌单',
}, 'plugin');

class SpeedFakePlayer extends FakePlayer {
  final speeds = StreamController<double>.broadcast();
  double currentSpeed = 1;

  @override
  double get speed => currentSpeed;

  @override
  Stream<double> get speedStream => speeds.stream;

  @override
  Future<void> setSpeed(double speed) async {
    currentSpeed = speed;
    speeds.add(speed);
  }

  @override
  Future<void> dispose() async {
    await speeds.close();
    await super.dispose();
  }
}

class VolumeFakePlayer extends FakePlayer {
  final volumes = StreamController<double>.broadcast();
  double currentVolume = 1;

  @override
  double get volume => currentVolume;

  @override
  Stream<double> get volumeStream => volumes.stream;

  @override
  Future<void> setVolume(double volume) async {
    currentVolume = volume;
    volumes.add(volume);
  }

  @override
  Future<void> dispose() async {
    await volumes.close();
    await super.dispose();
  }
}

class QueueIndicatorPlayer extends FakePlayer {
  final playerStates = StreamController<PlayerState>.broadcast();

  @override
  Stream<PlayerState> get playerStateStream => playerStates.stream;

  @override
  Future<void> dispose() async {
    await playerStates.close();
    await super.dispose();
  }
}

class TimedFakePlayer extends FakePlayer {
  final durations = StreamController<Duration?>.broadcast();
  final bufferedPositions = StreamController<Duration>.broadcast();
  Duration? soughtPosition;

  @override
  Duration? get duration => const Duration(minutes: 3, seconds: 45);

  @override
  Stream<Duration?> get durationStream => durations.stream;

  @override
  Stream<Duration> get bufferedPositionStream => bufferedPositions.stream;

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    soughtPosition = position;
    await super.seek(position, index: index);
    if (position != null) playbackPositions.add(position);
  }

  @override
  Future<void> dispose() async {
    await durations.close();
    await bufferedPositions.close();
    await super.dispose();
  }
}

class DelayedFakePlayer extends FakePlayer {
  Completer<void>? pending;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    await pending?.future;
    return super.setAudioSource(
      audioSource,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }
}

class LyricsRetryController extends MusicController {
  LyricsRetryController() : super(player: FakePlayer());
  bool? lastForceRefresh;

  @override
  Future<void> loadLyrics({bool forceRefresh = false}) async {
    lastForceRefresh = forceRefresh;
    lyricsError = null;
    lyrics = [LyricLine(time: Duration.zero, content: '重新获取的歌词')];
    notifyListeners();
  }
}

class RapidSkipPlayer extends FakePlayer {
  bool delayLoads = false;
  int stopCalls = 0;
  final pendingLoads = <Completer<void>>[];

  @override
  Future<void> stop() async {
    stopCalls++;
    await super.stop();
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    if (delayLoads) {
      final pending = Completer<void>();
      pendingLoads.add(pending);
      await pending.future;
    }
    return super.setAudioSource(
      audioSource,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }
}

class QueueTestController extends MusicController {
  QueueTestController(FakePlayer player)
    : super(player: player, audioCache: UnavailableAudioCache());
  final requests = <String>[];
  final pages = <String, Completer<(List<Song>, String?)>>{};

  @override
  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    String? cursor,
  }) {
    requests.add(cursor!);
    return pages.putIfAbsent(cursor, Completer.new).future;
  }
}

Future<void> flush() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('队列去重、移动、删除当前歌曲及清空不修改原列表', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final a = song('a'), b = song('b'), c = song('c');
    final playlist = [a, b, c, b];
    await music.play(b, songs: playlist);
    expect(music.queue.map((s) => s.id), ['a', 'b', 'c']);
    expect(music.addToQueue(a), 0);
    expect(music.addToQueue(a, next: true), 1);
    expect(music.queue.map((s) => s.id), ['b', 'a', 'c']);
    expect(music.queueIndex, 0);
    await music.removeQueueIndex(0);
    expect(music.current?.id, 'a');
    expect(playlist.map((s) => s.id), ['a', 'b', 'c', 'b']);
    await music.clearQueue();
    expect(music.queue, isEmpty);
    expect(music.current, isNull);
    expect(player.isPlaying, isFalse);
    music.dispose();
  });

  test('外部歌曲切回普通列表，当前歌曲播放完后继续普通列表', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final normal = [song('n1'), song('n2')];
    final playlist = [song('a'), song('b')];
    await music.play(normal.first, songs: normal);
    await music.play(playlist.first, songs: playlist, playlist: onlinePlaylist);
    music.addToQueue(playlist.last);
    expect(music.queue.map((s) => s.id), ['a', 'b']);

    music.addToQueue(song('external'));
    expect(music.queue.map((s) => s.id), ['n1', 'n2', 'external']);
    expect(music.current?.id, 'a');
    expect(music.queueIndex, -1);
    expect(player.isPlaying, isTrue);
    await music.nextTrack(automatic: true);
    expect(music.current?.id, 'n1');
    music.dispose();
  });

  test('歌单歌曲正在解析时切换列表仍能继续当前播放', () async {
    final player = DelayedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('normal'));
    player.pending = Completer<void>();
    final playing = music.play(
      song('a'),
      songs: [song('a')],
      playlist: onlinePlaylist,
    );
    await flush();
    expect(music.resolvingSong?.id, 'a');
    music.addToQueue(song('external'));
    player.pending!.complete();
    await playing;
    expect(music.current?.id, 'a');
    expect(music.queueIndex, -1);
    expect(music.queue.map((s) => s.id), ['normal', 'external']);
    expect(music.canSkipTracks, isTrue);
    player.pending = null;
    await music.nextTrack();
    expect(music.current?.id, 'normal');
    music.dispose();
  });

  test('清空列表保留当前歌曲并继续播放，恢复后仍保留', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b'), song('c')];
    await music.play(songs[1], songs: songs);
    await music.clearQueueExceptCurrent();
    expect(music.queue.map((song) => song.id), ['b']);
    expect(music.queueIndex, 0);
    expect(music.current?.id, 'b');
    expect(player.isPlaying, isTrue);
    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(restored.queue.map((song) => song.id), ['b']);
    expect(restored.current?.id, 'b');
    music.dispose();
    restored.dispose();
  });

  test('清空列表时保留正在加载的歌曲', () async {
    final player = DelayedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    player.pending = Completer<void>();
    final playing = music.play(song('a'), songs: [song('a'), song('b')]);
    await flush();
    await music.clearQueueExceptCurrent();
    expect(music.queue.map((song) => song.id), ['a']);
    player.pending!.complete();
    await playing;
    expect(music.current?.id, 'a');
    expect(player.isPlaying, isTrue);
    music.dispose();
  });

  test('没有当前歌曲时清空整个列表', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    music.addToQueue(song('a'));
    await music.clearQueueExceptCurrent();
    expect(music.queue, isEmpty);
    music.dispose();
  });

  test('外部歌曲已在普通列表时仍通知切换并保存', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('normal'));
    await music.play(song('a'), songs: [song('a')], playlist: onlinePlaylist);
    var notifications = 0;
    music.addListener(() => notifications++);
    expect(music.addToQueue(song('normal')), 0);
    expect(notifications, greaterThan(0));
    expect(music.canSkipTracks, isTrue);
    await flush();
    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(restored.queue.map((s) => s.id), ['normal']);
    expect(restored.current?.id, 'a');
    expect(restored.canSkipTracks, isTrue);
    music.dispose();
    restored.dispose();
  });

  test('清空歌单队列不会清空独立保存的普通列表', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('normal'));
    await music.play(song('a'), songs: [song('a')], playlist: onlinePlaylist);
    await music.clearQueue();
    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    restored.addToQueue(song('external'));
    expect(restored.queue.map((s) => s.id), ['normal', 'external']);
    music.dispose();
    restored.dispose();
  });

  test('下一首和立即播放外部歌曲切换到普通列表', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('normal'));
    await music.play(song('a'), songs: [song('a')], playlist: onlinePlaylist);
    music.addToQueue(song('next'), next: true);
    expect(music.queue.map((s) => s.id), ['next', 'normal']);
    await music.nextTrack();
    expect(music.current?.id, 'next');

    await music.play(song('a'), songs: [song('a')], playlist: onlinePlaylist);
    final index = music.addToQueue(song('now'));
    await music.playQueueIndex(index);
    expect(music.current?.id, 'now');
    expect(music.queue.map((s) => s.id), ['next', 'normal', 'now']);
    music.dispose();
  });

  test('歌单已加载歌曲保持歌单队列，旧分页不会污染普通列表', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    await music.play(song('normal'));
    await music.play(
      song('a'),
      songs: [song('a')],
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    music.notePlaylistSongs(onlinePlaylist, [song('known')]);
    music.addToQueue(song('known'));
    expect(music.queue.map((s) => s.id), ['a', 'known']);
    music.addToQueue(song('from-detail'), playlist: onlinePlaylist);
    expect(music.queue.map((s) => s.id), ['a', 'known', 'from-detail']);
    music.addToQueue(song('external'));
    music.pages['p2']!.complete(([song('stale')], null));
    await flush();
    expect(music.queue.map((s) => s.id), ['normal', 'external']);
    expect(music.queueCursor, isNull);
    music.dispose();
  });

  test('本地歌单播放和普通列表分开维护', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('normal'));
    await music.play(
      song('a'),
      songs: [song('a'), song('b')],
      localPlaylistId: 'local',
    );
    music.addToQueue(song('b'));
    expect(music.queue.map((s) => s.id), ['a', 'b']);
    music.addToQueue(song('added-in-local'), localPlaylistId: 'local');
    expect(music.queue.map((s) => s.id), ['a', 'b', 'added-in-local']);
    music.addToQueue(song('outside'));
    expect(music.queue.map((s) => s.id), ['normal', 'outside']);
    music.dispose();
  });

  test('恢复歌单与普通列表，以及切换后仍在播放的歌曲', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('normal'));
    await music.play(song('a'), songs: [song('a')], playlist: onlinePlaylist);
    music.notePlaylistSongs(onlinePlaylist, [song('known')]);
    await flush();
    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    restored.addToQueue(song('known'));
    expect(restored.queue.map((s) => s.id), ['a', 'known']);
    restored.addToQueue(song('external'));
    expect(restored.queue.map((s) => s.id), ['normal', 'external']);
    expect(restored.current?.id, 'a');
    await flush();
    final player = FakePlayer();
    final again = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await again.initialize();
    expect(again.current?.id, 'a');
    expect(again.queueIndex, -1);
    expect(again.queue.map((s) => s.id), ['normal', 'external']);
    await again.togglePlayback();
    expect(player.isPlaying, isTrue);
    expect(again.current?.id, 'a');
    await again.nextTrack(automatic: true);
    expect(again.current?.id, 'normal');
    music.dispose();
    restored.dispose();
    again.dispose();
  });

  test('顺序播放手动和自动切歌时首尾衔接', () async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b'), song('c')];
    await music.play(songs.last, songs: songs);
    await music.nextTrack(automatic: true);
    expect(music.current?.id, 'a');
    await music.previousTrack();
    expect(music.current?.id, 'c');
    await music.nextTrack();
    expect(music.current?.id, 'a');
    await music.previousTrack();
    expect(music.current?.id, 'c');
    music.dispose();
  });

  test('顺序播放从第一首切到上一首时加载在线歌单剩余歌曲', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    final songs = [song('a'), song('b'), song('c'), song('d'), song('e')];
    await music.play(
      songs.first,
      songs: songs,
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    final previous = music.previousTrack();
    expect(music.requests, ['p2']);
    music.pages['p2']!.complete(([song('f')], 'p3'));
    await flush();
    music.pages['p3']!.complete(([song('g')], null));
    await previous;
    expect(music.current?.id, 'g');
    music.dispose();
  });

  test('等待在线歌单分页时连续点击下一首会依次跳过歌曲', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    final songs = [song('a'), song('b'), song('c'), song('d'), song('e')];
    await music.play(
      songs.last,
      songs: songs,
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    final first = music.nextTrack();
    final second = music.nextTrack();
    music.pages['p2']!.complete(([song('f'), song('g'), song('h')], null));
    await Future.wait([first, second]);
    expect(music.current?.id, 'g');
    expect(music.playbackError, isNull);
    music.dispose();
  });

  test('等待在线歌单分页时点击上一首会取消待处理的下一首', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    final songs = [song('a'), song('b'), song('c'), song('d'), song('e')];
    await music.play(
      songs.last,
      songs: songs,
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    final next = music.nextTrack();
    await music.previousTrack();
    music.pages['p2']!.complete(([song('f'), song('g')], null));
    await next;
    expect(music.current?.id, 'd');
    music.dispose();
  });

  test('播放模式的自动切歌和随机播放历史', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b'), song('c')];
    await music.play(songs[2], songs: songs);
    await music.nextTrack(automatic: true);
    expect(music.current?.id, 'a');
    await music.playQueueIndex(2);
    music.setPlaybackMode(PlaybackMode.repeatAll);
    await music.nextTrack(automatic: true);
    expect(music.current?.id, 'a');
    await music.previousTrack();
    expect(music.current?.id, 'c');
    music.setPlaybackMode(PlaybackMode.repeatOne);
    await music.nextTrack(automatic: true);
    expect(player.seekCount, 1);
    expect(music.current?.id, 'c');
    await music.previousTrack();
    expect(music.current?.id, 'b');
    music.setPlaybackMode(PlaybackMode.shuffle);
    await music.nextTrack();
    final next = music.current!.id;
    expect(next, isNot('b'));
    await music.previousTrack();
    expect(music.current?.id, 'b');
    await music.nextTrack();
    expect(music.current?.id, next);
    music.dispose();
  });

  test('播放完成时各模式都能从队列末尾继续播放', () async {
    for (final mode in PlaybackMode.values) {
      final player = FakePlayer();
      final music = MusicController(
        player: player,
        audioCache: UnavailableAudioCache(),
      );
      await music.initialize();
      final songs = [song('a'), song('b')];
      await music.play(songs.last, songs: songs);
      if (mode == PlaybackMode.repeatCount) {
        music.setPlaybackCount(2);
        await music.nextTrack(automatic: true);
        expect(music.current?.id, 'b');
        expect(player.seekCount, 1);
      } else {
        music.setPlaybackMode(mode);
      }

      player.states.add(ProcessingState.completed);
      await flush();
      expect(music.current?.id, mode == PlaybackMode.repeatOne ? 'b' : 'a');
      expect(player.isPlaying, isTrue);
      if (mode == PlaybackMode.repeatOne) expect(player.seekCount, 1);
      music.dispose();
    }
  });

  test('随机播放只有一首歌时，播放完成后重新播放', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final onlySong = song('a');
    await music.play(onlySong, songs: [onlySong]);
    music.setPlaybackMode(PlaybackMode.shuffle);

    player.states.add(ProcessingState.completed);
    await flush();
    expect(music.current?.id, 'a');
    expect(player.loaded.length, 2);
    expect(player.isPlaying, isTrue);
    music.dispose();
  });

  test('设置次数后每首歌播放指定次数，切歌和恢复时保留正确进度', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs.first, songs: songs);
    music.setPlaybackCount(3);
    await music.nextTrack(automatic: true);
    expect(player.seekCount, 1);
    expect(music.current?.id, 'a');
    await flush();

    final restoredPlayer = FakePlayer();
    final restored = MusicController(
      player: restoredPlayer,
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(restored.playbackMode, PlaybackMode.repeatCount);
    expect(restored.playbackCount, 3);
    await restored.togglePlayback();
    await restored.nextTrack(automatic: true);
    expect(restored.current?.id, 'a');
    expect(restoredPlayer.seekCount, 1);
    await restored.nextTrack(automatic: true);
    expect(restored.current?.id, 'b');
    await restored.nextTrack(automatic: true);
    expect(restored.current?.id, 'b');
    expect(restoredPlayer.seekCount, 2);
    await restored.previousTrack();
    await restored.nextTrack(automatic: true);
    expect(restored.current?.id, 'a');
    expect(restoredPlayer.seekCount, 3);
    music.dispose();
    restored.dispose();
  });

  testWidgets('本地歌单详情随平板或电脑窗口宽度切换列数', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.createLocalPlaylist('测试歌单', initialSong: song('a'));
    final id = music.localPlaylists.last.id;
    await music.addSongToPlaylist(id, song('b'));
    await tester.pumpWidget(
      MaterialApp(
        home: LocalPlaylistDetail(music: music, id: id, wideLayout: true),
      ),
    );
    await tester.pumpAndSettle();
    var a = tester.getTopLeft(find.text('歌曲a'));
    var b = tester.getTopLeft(find.text('歌曲b'));
    expect(b.dx, greaterThan(a.dx));
    expect(b.dy, a.dy);
    tester.view.physicalSize = const Size(700, 1200);
    await tester.pumpAndSettle();
    a = tester.getTopLeft(find.text('歌曲a'));
    b = tester.getTopLeft(find.text('歌曲b'));
    expect(b.dx, a.dx);
    expect(b.dy, greaterThan(a.dy));
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('单击飞向播放列表，双击飞向播放按钮', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final a = song('a');
    const b = Song(
      id: 'b',
      title: '歌曲b',
      artist: '歌手',
      source: 'test',
      sourceId: 'plugin',
      url: 'https://example.com/b.mp3',
      cover: 'https://example.com/cover.jpg',
    );
    await music.play(a);
    await music.createLocalPlaylist('测试歌单', initialSong: b);
    await tester.pumpWidget(
      MaterialApp(
        home: LocalPlaylistDetail(
          music: music,
          id: music.localPlaylists.last.id,
        ),
      ),
    );
    await tester.tap(find.text('歌曲b'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    final flight = find.byKey(const ValueKey('queue_add_flight'));
    expect(flight, findsOneWidget);
    var cover = find.descendant(of: flight, matching: find.byType(Image));
    expect(
      tester.widget<Image>(cover).image,
      const NetworkImage('https://example.com/cover.jpg'),
    );
    expect(
      find.descendant(
        of: flight,
        matching: find.byIcon(Icons.music_note_rounded),
      ),
      findsNothing,
    );
    final target = tester.getCenter(find.byTooltip('播放列表'));
    final initialDistance = (tester.getCenter(flight) - target).distance;
    await tester.pump(const Duration(milliseconds: 320));
    expect(
      (tester.getCenter(flight) - target).distance,
      lessThan(initialDistance),
    );
    await tester.pump(const Duration(milliseconds: 280));
    expect((tester.getCenter(flight) - target).distance, lessThan(3));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(flight, findsNothing);
    expect(music.queue.map((item) => item.id), ['a', 'b']);

    await tester.tap(find.text('歌曲b'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(flight, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(flight, findsNothing);

    await tester.tap(find.text('歌曲b'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲b'));
    await tester.pump();
    await tester.pump();
    expect(music.current?.id, 'b');
    expect(flight, findsOneWidget);
    cover = find.descendant(of: flight, matching: find.byType(Image));
    expect(
      tester.widget<Image>(cover).image,
      const NetworkImage('https://example.com/cover.jpg'),
    );
    final playbackTarget = tester.getCenter(
      find.byKey(const ValueKey('mini_playback_animation_target')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - playbackTarget).distance, lessThan(3));
    expect((tester.getCenter(flight) - target).distance, greaterThan(30));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(flight, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('首次单击加入队列并可通过提示查看，不显示播放卡片', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.createLocalPlaylist('测试歌单', initialSong: song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: LocalPlaylistDetail(
          music: music,
          id: music.localPlaylists.last.id,
        ),
      ),
    );
    expect(find.byType(MusicMiniPlayer), findsNothing);
    await tester.tap(find.text('歌曲a'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(music.queue.map((song) => song.id), ['a']);
    expect(music.current, isNull);
    expect(find.byType(MusicMiniPlayer), findsNothing);
    expect(find.byKey(const ValueKey('queue_add_flight')), findsNothing);
    expect(find.text('已加入播放列表'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.text('播放列表 (1)'), findsOneWidget);
    expect(find.text('歌曲a'), findsNWidgets(2));
    final queueSheet = find.byType(BottomSheet);
    expect(tester.widget<BottomSheet>(queueSheet).showDragHandle, isTrue);
    await tester.dragFrom(
      tester.getTopLeft(queueSheet) + const Offset(200, 20),
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    expect(find.text('播放列表 (1)'), findsNothing);
    expect(music.queue.map((song) => song.id), ['a']);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('带查看按钮的加入队列提示三秒后消失', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: MusicPageScaffold(
          music: music,
          body: QueueSongTile(
            music: music,
            song: song('a'),
            child: const Text('加入歌曲'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('加入歌曲'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('已加入播放列表'), findsOneWidget);
    expect(find.text('查看'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('已加入播放列表'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('已加入播放列表'), findsNothing);
    expect(find.text('查看'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('加入队列提示在页面跳转后消失', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => MusicPageScaffold(
                    music: music,
                    appBar: AppBar(title: const Text('歌曲页面')),
                    body: Column(
                      children: [
                        QueueSongTile(
                          music: music,
                          song: song('a'),
                          child: const Text('加入歌曲'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const Scaffold(body: Text('下一个页面')),
                            ),
                          ),
                          child: const Text('前往下一页'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('打开歌曲页面'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开歌曲页面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入歌曲'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('已加入播放列表'), findsOneWidget);
    await tester.tap(find.text('前往下一页'));
    await tester.pumpAndSettle();
    expect(find.text('已加入播放列表'), findsNothing);
    Navigator.of(tester.element(find.text('下一个页面'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('已加入播放列表'), findsNothing);
    await tester.tap(find.text('加入歌曲'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('歌曲已在播放列表中'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('歌曲已在播放列表中'), findsNothing);
    expect(find.text('打开歌曲页面'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('首次双击播放时封面飞向加载中的播放按钮', (tester) async {
    final player = DelayedFakePlayer()..pending = Completer<void>();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.createLocalPlaylist('测试歌单', initialSong: song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: LocalPlaylistDetail(
          music: music,
          id: music.localPlaylists.last.id,
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲a'));
    await tester.pump();
    await tester.pump();
    expect(music.resolvingSong?.id, 'a');
    final flight = find.byKey(const ValueKey('queue_add_flight'));
    expect(flight, findsOneWidget);
    expect(
      find.descendant(
        of: flight,
        matching: find.byIcon(Icons.music_note_rounded),
      ),
      findsNothing,
    );
    final playbackTarget = tester.getCenter(
      find.byKey(const ValueKey('mini_playback_animation_target')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - playbackTarget).distance, lessThan(3));
    player.pending!.complete();
    await tester.pumpAndSettle();
    expect(music.current?.id, 'a');
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('关闭动画时仍可单击加入播放列表', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.createLocalPlaylist('测试歌单', initialSong: song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: LocalPlaylistDetail(
            music: music,
            id: music.localPlaylists.last.id,
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(music.queue.map((item) => item.id), ['a']);
    expect(find.byKey(const ValueKey('queue_add_flight')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('歌单歌曲显示封面，长按振动并提供歌曲操作', (tester) async {
    final feedback = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') feedback.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final a = song('a'), b = song('b'), c = song('c');
    await music.play(a, songs: [a, b, c]);
    await music.createLocalPlaylist('测试歌单', initialSong: c);
    final playlistId = music.localPlaylists.last.id;
    await tester.pumpWidget(
      MaterialApp(
        home: LocalPlaylistDetail(music: music, id: playlistId),
      ),
    );

    final row = find.ancestor(
      of: find.text('歌曲c'),
      matching: find.byType(QueueSongTile),
    );
    expect(
      find.descendant(of: row, matching: find.byType(Artwork)),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ListTile>(
            find.descendant(of: row, matching: find.byType(ListTile)),
          )
          .trailing,
      isNull,
    );
    await tester.longPress(find.text('歌曲c'));
    await tester.pumpAndSettle();
    expect(feedback.map((call) => call.arguments), [
      'HapticFeedbackType.mediumImpact',
    ]);
    expect(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('歌曲c')),
      findsNothing,
    );
    expect(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('歌手')),
      findsNothing,
    );
    for (final entry in {
      '播放': Icons.play_arrow_rounded,
      '下一首播放': Icons.playlist_play_rounded,
      '添加到我喜欢': Icons.favorite_border_rounded,
      '下载': Icons.download_rounded,
      '从歌单移除': Icons.remove_circle_outline_rounded,
    }.entries) {
      final tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, entry.key),
      );
      expect((tile.leading as Icon).icon, entry.value);
    }
    await tester.tap(find.text('下一首播放'));
    await tester.pumpAndSettle();
    expect(music.queue.map((item) => item.id), ['a', 'c', 'b']);
    expect(music.current?.id, 'a');
    await tester.longPress(find.text('歌曲c'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到我喜欢'));
    await tester.pumpAndSettle();
    expect(music.isFavorite(c), isTrue);
    await tester.longPress(find.text('歌曲c'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'c');
    expect(music.queue.map((item) => item.id), ['a', 'c', 'b']);
    await tester.longPress(
      find.descendant(of: row, matching: find.text('歌曲c')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('从歌单移除'));
    await tester.pumpAndSettle();
    expect(music.localPlaylists.last.songs, isEmpty);
    expect(music.isFavorite(c), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('歌单单击加入队列，双击播放并在播放器显示加载', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = DelayedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final a = song('a'), b = song('b'), c = song('c');
    await music.play(a);
    await music.addSongToPlaylist(LocalPlaylist.favoritesId, b);
    await music.addSongToPlaylist(LocalPlaylist.favoritesId, c);
    await tester.pumpWidget(
      MaterialApp(
        home: LocalPlaylistDetail(music: music, id: LocalPlaylist.favoritesId),
      ),
    );
    await tester.tap(find.text('歌曲b'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(music.queue.map((song) => song.id), ['a', 'b']);
    expect(music.current?.id, 'a');

    player.pending = Completer<void>();
    await tester.tap(find.text('歌曲c'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲c'));
    await tester.pump();
    expect(music.queue.map((song) => song.id), ['a', 'b', 'c']);
    expect(music.current?.id, 'c');
    expect(music.resolvingSong?.id, 'c');
    final card = find.byType(MusicMiniPlayer);
    expect(
      find.descendant(of: card, matching: find.text('歌曲c')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    final loadingButtons = find.descendant(
      of: card,
      matching: find.byType(IconButton),
    );
    expect(loadingButtons, findsNWidgets(2));
    for (final button in tester.widgetList<IconButton>(loadingButtons)) {
      expect(button.onPressed, isNotNull);
    }
    await tester.tap(find.byTooltip('从我喜欢的音乐移除'));
    await tester.pump();
    expect(music.isFavorite(c), isFalse);
    await tester.tap(find.byTooltip('添加到我喜欢的音乐'));
    await tester.pump();
    expect(music.isFavorite(c), isTrue);
    await tester.tap(find.byTooltip('播放列表'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(BottomSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.descendant(of: card, matching: find.text('歌曲c')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final playerPage = find.byKey(const ValueKey('player_page'));
    expect(playerPage, findsOneWidget);
    expect(
      find.descendant(of: playerPage, matching: find.text('歌曲c')),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('player_playback_button')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.drag(card, const Offset(-120, 0));
    await tester.pump();
    expect(music.isFavorite(c), isTrue);
    expect(music.resolvingSong?.id, 'c');
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('歌曲c'),
          matching: find.byType(QueueSongTile),
        ),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    player.pending!.complete();
    await tester.pumpAndSettle();
    expect(music.current?.id, 'c');
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == '从我喜欢的音乐移除',
            ),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byTooltip('播放列表'));
    await tester.pumpAndSettle();
    final queueRow = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('歌曲b'),
    );
    await tester.tap(queueRow);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(queueRow);
    await tester.pumpAndSettle();
    expect(music.current?.id, 'b');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('首次播放的加载和失败重试显示在播放卡片', (tester) async {
    final player = DelayedFakePlayer()..pending = Completer<void>();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final track = song('a');
    await tester.pumpWidget(
      MaterialApp(
        home: MusicPageScaffold(
          music: music,
          body: QueueSongTile(
            music: music,
            song: track,
            child: const ListTile(title: Text('歌曲a')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲a'));
    await tester.pump();
    expect(music.resolvingSong?.id, 'a');
    expect(
      find.descendant(
        of: find.byType(MusicMiniPlayer),
        matching: find.text('歌曲a'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('加载'), findsNothing);
    final loadingButtons = find.descendant(
      of: find.byType(MusicMiniPlayer),
      matching: find.byType(IconButton),
    );
    expect(loadingButtons, findsNWidgets(2));
    for (final button in tester.widgetList<IconButton>(loadingButtons)) {
      expect(button.onPressed, isNotNull);
    }
    expect(
      find.descendant(
        of: find.byType(MusicMiniPlayer),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(MusicMiniPlayer),
        matching: find.text('歌曲a'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final playerPage = find.byKey(const ValueKey('player_page'));
    expect(playerPage, findsOneWidget);
    expect(
      find.descendant(of: playerPage, matching: find.text('歌曲a')),
      findsWidgets,
    );
    expect(music.resolvingSong?.id, 'a');

    player.pending!.completeError(StateError('failed'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: playerPage, matching: find.text('歌曲a')),
      findsWidgets,
    );
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsOneWidget);
    expect(find.text('播放失败，请检查网络或重试'), findsOneWidget);
    expect(music.current?.id, 'a');
    player.pending = null;
    final playButton = find.descendant(
      of: find.byType(MusicMiniPlayer),
      matching: find.byTooltip('播放'),
    );
    expect(
      find.descendant(
        of: playButton,
        matching: find.byIcon(Icons.play_arrow_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(playButton);
    await tester.pumpAndSettle();
    expect(music.current?.id, 'a');
    expect(music.playbackError, isNull);
    expect(player.playing, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('播放卡片可收藏当前歌曲并左右滑动切歌', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b'), song('c')];
    await music.play(songs[1], songs: songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('添加到我喜欢的音乐'));
    await tester.pumpAndSettle();
    expect(music.isFavorite(songs[1]), isTrue);
    expect(find.byTooltip('从我喜欢的音乐移除'), findsOneWidget);
    await tester.drag(find.text('歌曲b'), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'c');
    expect(find.byTooltip('添加到我喜欢的音乐'), findsOneWidget);
    await tester.drag(find.text('歌曲c'), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'b');
    await tester.tap(find.byTooltip('从我喜欢的音乐移除'));
    await tester.pumpAndSettle();
    expect(music.isFavorite(songs[1]), isFalse);
    await tester.tap(find.text('歌曲b'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放页'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('播放页加载时中央按钮显示进度并在完成后恢复', (tester) async {
    final player = DelayedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs.first, songs: songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlaybackModeMenu>(find.byType(PlaybackModeMenu)).iconSize,
      30,
    );
    for (final label in ['上一首', '下一首', '播放列表']) {
      final button = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == label,
      );
      expect(tester.widget<IconButton>(button.last).iconSize, 30);
    }
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('player_playback_button')),
          )
          .iconSize,
      38,
    );
    final button = find.byKey(const ValueKey('player_playback_button'));
    final originalSize = tester.getSize(button);
    expect(tester.widget<IconButton>(button).onPressed, isNotNull);

    player.pending = Completer<void>();
    final switching = music.nextTrack();
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('player_page')),
        matching: find.text('歌曲b'),
      ),
      findsWidgets,
    );
    expect(tester.widget<IconButton>(button).onPressed, isNull);
    expect(tester.getSize(button), originalSize);
    expect(
      find.descendant(
        of: button,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(LinearProgressIndicator),
      ),
      findsNothing,
    );
    await tester.tap(button);
    expect(music.resolvingSong?.id, 'b');

    player.pending!.complete();
    await switching;
    await tester.pumpAndSettle();
    expect(music.current?.id, 'b');
    expect(tester.widget<IconButton>(button).onPressed, isNotNull);
    expect(
      find.descendant(
        of: button,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('全屏播放页立即显示新歌，加载失败后仍保留新歌', (tester) async {
    final player = DelayedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs.first, songs: songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    player.pending = Completer<void>();
    final switching = music.playQueueIndex(1);
    await tester.pump();
    final page = find.byKey(const ValueKey('player_page'));
    expect(find.descendant(of: page, matching: find.text('歌曲b')), findsWidgets);
    expect(find.descendant(of: page, matching: find.text('歌曲a')), findsNothing);
    player.pending!.completeError(StateError('failed'));
    await tester.pumpAndSettle();
    await switching;
    expect(find.descendant(of: page, matching: find.text('歌曲b')), findsWidgets);
    expect(find.descendant(of: page, matching: find.text('歌曲a')), findsNothing);
    expect(find.descendant(of: page, matching: find.text('重试')), findsNothing);
    final playButton = find.byKey(const ValueKey('player_playback_button'));
    expect(
      find.descendant(
        of: playButton,
        matching: find.byIcon(Icons.play_arrow_rounded),
      ),
      findsOneWidget,
    );
    player.pending = null;
    await tester.tap(playButton);
    await tester.pumpAndSettle();
    expect(music.current?.id, 'b');
    expect(music.playbackError, isNull);
    expect(player.playing, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('播放页加载时可以连续前后切歌', (tester) async {
    final player = RapidSkipPlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b'), song('c')];
    await music.play(songs.first, songs: songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (_, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    player.delayLoads = true;
    final stopsBefore = player.stopCalls;
    await tester.tap(find.byTooltip('下一首'));
    await tester.pump();
    expect(music.resolvingSong?.id, 'b');
    await tester.tap(find.byTooltip('下一首'));
    await tester.pump();
    expect(music.resolvingSong?.id, 'c');
    expect(player.stopCalls, greaterThan(stopsBefore));
    await tester.tap(find.byTooltip('上一首'));
    await tester.pump();
    expect(music.resolvingSong?.id, 'b');
    expect(player.pendingLoads, hasLength(3));
    player.pendingLoads.last.complete();
    await tester.pump();
    await tester.pump();
    expect(music.current?.id, 'b');
    for (final pending in player.pendingLoads.take(2)) {
      pending.complete();
    }
    await tester.pumpAndSettle();
    expect(music.current?.id, 'b');
    expect(music.playbackError, isNull);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('播放页提供播放方式及进度条下方的常用操作', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await music.createLocalPlaylist('测试歌单');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byTooltip('喜欢')).dy,
      lessThan(tester.getTopLeft(find.byTooltip('播放方式')).dy),
    );
    expect(
      tester.getTopLeft(find.byTooltip('播放方式')).dx,
      lessThan(tester.getTopLeft(find.byTooltip('上一首')).dx),
    );
    expect(
      tester.getTopLeft(find.byTooltip('播放列表').last).dx,
      greaterThan(tester.getTopLeft(find.byTooltip('下一首')).dx),
    );
    await tester.tap(find.byTooltip('播放方式'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final modeMenu = find.byKey(const ValueKey('playback_mode_menu'));
    final playerScheme = Theme.of(tester.element(find.byTooltip('播放方式')))
        .colorScheme;
    expect(
      tester.widget<Material>(modeMenu).color,
      playerScheme.surfaceContainer,
    );
    final initialTop = tester.getTopLeft(modeMenu).dy;
    await tester.pumpAndSettle();
    expect(initialTop, greaterThan(tester.getTopLeft(modeMenu).dy));
    expect(
      tester.getBottomLeft(modeMenu).dy,
      lessThan(tester.getTopLeft(find.byTooltip('播放方式')).dy),
    );
    expect(
      find.descendant(of: modeMenu, matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    expect(find.text('随机播放'), findsOneWidget);
    expect(find.text('顺序播放'), findsOneWidget);
    expect(find.text('单曲循环'), findsOneWidget);
    expect(find.text('列表循环'), findsNothing);
    final settledTop = tester.getTopLeft(modeMenu).dy;
    await tester.tap(find.text('随机播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(modeMenu, findsOneWidget);
    expect(tester.getTopLeft(modeMenu).dy, greaterThan(settledTop));
    await tester.pumpAndSettle();
    expect(music.playbackMode, PlaybackMode.shuffle);
    await tester.tap(find.byTooltip('播放方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置次数'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(music.playbackMode, PlaybackMode.repeatCount);
    expect(music.playbackCount, 3);
    await tester.tap(find.byTooltip('喜欢'));
    await tester.pumpAndSettle();
    expect(music.isFavorite(music.current!), isTrue);
    final actions = ['取消喜欢', '下载', '调节音量', '添加到歌单', '更多'];
    final actionCenters = actions
        .map((label) => tester.getCenter(find.byTooltip(label)))
        .toList();
    for (var i = 1; i < actionCenters.length; i++) {
      expect(actionCenters[i].dx, greaterThan(actionCenters[i - 1].dx));
      expect(actionCenters[i].dy, closeTo(actionCenters[0].dy, 0.01));
    }
    final progress = find.byKey(ObjectKey(music.current));
    final action = find.byTooltip('取消喜欢');
    final playback = find.byKey(const ValueKey('player_playback_button'));
    final upperGap =
        tester.getTopLeft(action).dy - tester.getBottomLeft(progress).dy;
    final lowerGap =
        tester.getTopLeft(playback).dy - tester.getBottomLeft(action).dy;
    expect(upperGap, closeTo(lowerGap, 0.01));
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == '下载',
            ),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      actionCenters.first.dy,
      greaterThan(tester.getBottomLeft(find.byType(Slider)).dy),
    );
    expect(find.text('添加到歌单'), findsNothing);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('更多'), findsOneWidget);
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet).last).showDragHandle,
      isTrue,
    );
    expect(
      tester.widget<Text>(find.text('更多')).style,
      Theme.of(tester.element(find.text('更多'))).textTheme.titleLarge,
    );
    expect(find.text('更多操作'), findsNothing);
    expect(find.text('添加到歌单'), findsNothing);
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加到歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试歌单'));
    await tester.pumpAndSettle();
    expect(
      music.localPlaylists
          .firstWhere((list) => list.name == '测试歌单')
          .songs
          .single
          .id,
      music.current!.id,
    );
    await tester.tap(find.byTooltip('添加到歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新歌单');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      music.localPlaylists
          .firstWhere((list) => list.name == '新歌单')
          .songs
          .single
          .id,
      music.current!.id,
    );
    final restored = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(
      restored.localPlaylists
          .firstWhere((list) => list.name == '新歌单')
          .songs
          .single
          .id,
      music.current!.id,
    );
    restored.dispose();
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('播放方式菜单在小屏幕上方显示并可滚动', (tester) async {
    tester.view.physicalSize = const Size(240, 180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(player: FakePlayer());
    await music.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomLeft,
            child: PlaybackModeMenu(music: music, iconOnly: true),
          ),
        ),
      ),
    );
    final button = find.byTooltip('播放方式');
    await tester.tap(button);
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('playback_mode_menu'));
    expect(
      tester.getBottomLeft(menu).dy,
      lessThan(tester.getTopLeft(button).dy),
    );
    expect(tester.getTopLeft(menu).dy, greaterThanOrEqualTo(0));
    await tester.drag(menu, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('单曲循环'));
    await tester.pumpAndSettle();
    expect(music.playbackMode, PlaybackMode.repeatOne);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('音量面板显示数值并在静音时切换图标', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final player = VolumeFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MusicMiniPlayer(music: music)),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    final button = find.byTooltip('调节音量');
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final popup = find.byKey(const ValueKey('volume_popup'));
    expect(
      tester.widget<Material>(popup).color,
      Theme.of(tester.element(button)).colorScheme.surfaceContainerHigh,
    );
    final slider = find.byKey(const ValueKey('volume_slider'));
    expect(
      tester.getBottomLeft(popup).dy,
      lessThanOrEqualTo(tester.getTopLeft(button).dy),
    );
    expect(find.text('100%'), findsOneWidget);

    tester.widget<Slider>(slider).onChanged!(0.42);
    await tester.pump();
    expect(player.volume, closeTo(0.42, 0.001));
    expect(find.text('42%'), findsOneWidget);
    await tester.drag(slider, const Offset(-300, 0));
    await tester.pump();
    expect(player.volume, 0);
    expect(find.text('0%'), findsOneWidget);
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('更多面板可选择倍速并显示当前选择', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = SpeedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('倍速播放'), findsOneWidget);
    expect(find.text('歌词时间调整'), findsOneWidget);
    expect(find.text('拉取歌词'), findsOneWidget);
    expect(find.text('0.0 秒'), findsOneWidget);
    final speedTitle = tester.getCenter(find.text('倍速播放'));
    final lyricsTitle = tester.getCenter(find.text('歌词时间调整'));
    final timerTitle = tester.getCenter(find.text('定时暂停'));
    expect(
      tester.getTopLeft(find.text('倍速播放')).dx,
      tester.getTopLeft(find.text('歌词时间调整')).dx,
    );
    expect(
      tester.getTopLeft(find.text('歌词时间调整')).dx,
      tester.getTopLeft(find.text('定时暂停')).dx,
    );
    expect(lyricsTitle.dy - speedTitle.dy, 64);
    expect(timerTitle.dy - lyricsTitle.dy, 128);
    await tester.tap(find.byTooltip('歌词快 0.1 秒'));
    await tester.pump();
    expect(find.text('0.1 秒'), findsOneWidget);
    expect(music.lyricsOffset, const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('歌词慢 0.1 秒'));
    await tester.tap(find.byTooltip('歌词慢 0.1 秒'));
    await tester.pump();
    expect(find.text('-0.1 秒'), findsOneWidget);
    expect(music.lyricsOffset, const Duration(milliseconds: -100));
    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    expect(find.text('0.25x'), findsOneWidget);
    expect(find.text('0.75x'), findsOneWidget);
    expect(find.text('1.75x'), findsOneWidget);
    await tester.tap(find.text('0.25x'));
    await tester.pumpAndSettle();
    expect(player.speed, 0.25);
    expect(find.text('0.25x'), findsOneWidget);
    expect(find.text('倍速播放'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.0x').last);
    await tester.pumpAndSettle();
    expect(player.speed, 1);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('歌词失败时隐藏说明，通过更多菜单重新拉取', (tester) async {
    final music = LyricsRetryController()
      ..current = song('a')
      ..lyricsError = '获取歌词失败，请重试';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    final lyricsArea = find.byKey(const ValueKey('player_lyrics_area'));
    music.lyricsLoading = true;
    music.notifyListeners();
    await tester.pump();
    expect(
      find.descendant(
        of: lyricsArea,
        matching: find.byType(CupertinoActivityIndicator),
      ),
      findsOneWidget,
    );
    music.lyricsLoading = false;
    music.notifyListeners();
    await tester.pump();
    expect(
      find.descendant(of: lyricsArea, matching: find.text('获取歌词失败，请重试')),
      findsNothing,
    );
    expect(
      find.descendant(of: lyricsArea, matching: find.text('重试')),
      findsNothing,
    );
    music.lyricsError = '';
    music.notifyListeners();
    await tester.pump();
    expect(
      find.descendant(of: lyricsArea, matching: find.text('重试')),
      findsNothing,
    );
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拉取歌词'));
    await tester.pumpAndSettle();
    expect(music.lastForceRefresh, isTrue);
    expect(find.text('重新获取的歌词'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('定时暂停支持快捷、自定义、取消，并在关闭播放页后暂停', (tester) async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();

    Future<void> openTimer() async {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      if (music.sleepTimerEnd != null) {
        final countdown = find.byKey(const ValueKey('sleep_timer_countdown'));
        expect(countdown, findsOneWidget);
        expect(
          tester.getTopLeft(countdown).dx,
          greaterThan(tester.getTopLeft(find.text('定时暂停')).dx),
        );
      }
      await tester.tap(find.text('定时暂停'));
      await tester.pumpAndSettle();
      final timerSheet = find.byType(BottomSheet).last;
      expect(
        find.descendant(of: timerSheet, matching: find.text('定时暂停')),
        findsOneWidget,
      );
      final title = find.descendant(
        of: timerSheet,
        matching: find.text('定时暂停'),
      );
      expect(
        tester.widget<Text>(title).style,
        Theme.of(tester.element(title)).textTheme.titleLarge,
      );
      expect(
        find.descendant(of: timerSheet, matching: find.text('到时间后暂停播放')),
        findsNothing,
      );
    }

    await openTimer();
    await tester.tap(find.text('30 分钟'));
    await tester.pumpAndSettle();
    expect(music.sleepTimerEnd, isNotNull);
    await openTimer();
    await tester.tap(find.text('取消定时'));
    await tester.pumpAndSettle();
    expect(music.sleepTimerEnd, isNull);

    await openTimer();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 1 到 1440 之间的整数'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(music.sleepTimerEnd, isNotNull);
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    expect(player.isPlaying, isTrue);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(player.isPlaying, isFalse);
    expect(music.sleepTimerEnd, isNull);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('播放卡片打开和关闭播放页时没有封面过渡', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(MusicMiniPlayer),
        matching: find.byType(ClipOval),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('关闭播放页'), findsOneWidget);
    expect(find.byKey(const ValueKey('player_cover_flight')), findsNothing);
    final playerPage = find.byKey(const ValueKey('player_page'));
    final openingTop = tester.getTopLeft(playerPage).dy;
    await tester.pumpAndSettle();
    expect(openingTop, greaterThan(tester.getTopLeft(playerPage).dy));

    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(playerPage).dy, greaterThan(0));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放页'), findsNothing);
    expect(find.byKey(const ValueKey('player_cover_flight')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('播放页显示并更新当前进度和总时长', (tester) async {
    final player = TimedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('03:45'), findsOneWidget);
    player.playbackPositions.add(const Duration(minutes: 1, seconds: 7));
    player.durations.add(const Duration(minutes: 4, seconds: 12));
    await tester.pumpAndSettle();
    expect(find.text('01:07'), findsOneWidget);
    expect(find.text('04:12'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('播放页拖动时实时显示目标进度，松手后定位并显示缓冲进度', (tester) async {
    final player = TimedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MusicMiniPlayer(music: music)),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();

    player.bufferedPositions.add(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Slider>(find.byType(Slider)).secondaryTrackValue,
      120000,
    );

    final slider = find.byType(Slider);
    final rect = tester.getRect(slider);
    final gesture = await tester.startGesture(
      Offset(rect.left + 24, rect.center.dy),
    );
    await gesture.moveTo(Offset(rect.center.dx, rect.center.dy));
    await tester.pump();
    final draggedValue = tester.widget<Slider>(slider).value;
    expect(draggedValue, inInclusiveRange(100000, 125000));
    expect(tester.widget<Slider>(slider).label, '01:52');
    expect(
      SliderTheme.of(tester.element(slider)).showValueIndicator,
      ShowValueIndicator.onDrag,
    );
    expect(find.text('01:52'), findsOneWidget);
    expect(player.seekCount, 0);

    player.playbackPositions.add(const Duration(seconds: 5));
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, draggedValue);
    expect(find.text('01:52'), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(player.seekCount, 1);
    expect(player.soughtPosition!.inMilliseconds, draggedValue.round());
    expect(find.text('01:52'), findsOneWidget);

    player.bufferedPositions.add(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).secondaryTrackValue, 225000);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  test('恢复队列、模式和进度，不自动播放并在继续时解析', () async {
    final player = FakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs[1], songs: songs);
    music.setPlaybackMode(PlaybackMode.shuffle);
    player.playbackPositions.add(const Duration(seconds: 23));
    await flush();
    await music.togglePlayback();
    final restoredPlayer = FakePlayer();
    final restored = MusicController(
      player: restoredPlayer,
      audioCache: UnavailableAudioCache(),
    );
    await restored.initialize();
    expect(restored.queue.map((s) => s.id), ['a', 'b']);
    expect(restored.current?.id, 'b');
    expect(restored.playbackMode, PlaybackMode.shuffle);
    expect(restoredPlayer.loaded, isEmpty);
    expect(restoredPlayer.isPlaying, isFalse);
    await restored.togglePlayback();
    expect(restoredPlayer.lastInitialPosition, const Duration(seconds: 23));
    expect(restoredPlayer.isPlaying, isTrue);
    music.dispose();
    restored.dispose();
  });

  test('旧的列表循环模式恢复为顺序播放', () async {
    SharedPreferences.setMockInitialValues({
      'playback_queue': jsonEncode({
        'version': 1,
        'songs': <Object>[],
        'index': -1,
        'mode': 'repeatAll',
      }),
    });
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    expect(music.playbackMode, PlaybackMode.sequential);
    music.dispose();
  });

  test('在线歌单预取、失败重试与替换队列时忽略过期结果', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(
      songs.first,
      songs: songs,
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    expect(music.requests, ['p2']);
    expect(music.queueLoading, isTrue);
    music.pages['p2']!.completeError(StateError('network'));
    await flush();
    expect(music.queueLoadError, isNotNull);
    music.pages.remove('p2');
    final retry = music.recoverQueueLoading();
    music.pages['p2']!.complete((
      [song('c'), song('d'), song('e'), song('f')],
      'p3',
    ));
    await retry;
    expect(music.queue.map((s) => s.id), ['a', 'b', 'c', 'd', 'e', 'f']);
    await music.playQueueIndex(3);
    expect(music.requests.last, 'p3');
    await music.play(song('new'));
    music.pages['p3']!.complete(([song('stale')], null));
    await flush();
    expect(music.queue.map((s) => s.id), ['new']);
    music.dispose();
  });

  test('在线歌单播到队尾时等待分页并在失败重试后继续', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    final first = song('a');
    await music.play(
      first,
      songs: [first],
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    music.pages['p2']!.completeError(StateError('network'));
    await flush();
    await music.nextTrack(automatic: true);
    expect(music.current?.id, 'a');
    music.pages.remove('p2');
    final retry = music.recoverQueueLoading();
    music.pages['p2']!.complete(([song('b')], null));
    await retry;
    expect(music.current?.id, 'b');
    music.dispose();
  });

  test('等待分页时手动切歌不会被旧的下一首操作覆盖', () async {
    final music = QueueTestController(FakePlayer());
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(
      songs.last,
      songs: songs,
      playlist: onlinePlaylist,
      cursor: 'p2',
    );
    final pendingNext = music.nextTrack();
    await music.playQueueIndex(0);
    music.pages['p2']!.complete(([song('c')], null));
    await pendingNext;
    expect(music.current?.id, 'a');
    music.dispose();
  });

  test('恢复的歌曲音源缺失时保留队列和进度，并允许重试', () async {
    final missing = Song(
      id: 'missing',
      title: '缺失',
      artist: '',
      source: 'test',
      sourceId: 'missing',
    );
    SharedPreferences.setMockInitialValues({
      'playback_queue': jsonEncode({
        'version': 1,
        'songs': LocalPlaylist(
          id: 'queue',
          name: '',
          songs: [missing],
        ).toJson()['songs'],
        'index': 0,
        'positionMs': 12000,
        'mode': 'sequential',
      }),
    });
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.togglePlayback();
    expect(music.queue.single.id, 'missing');
    expect(music.current?.id, 'missing');
    expect(music.playbackError, contains('音源'));
    await music.retryPlayback();
    expect(music.playbackError, contains('音源'));
    final prefs = await SharedPreferences.getInstance();
    await flush();
    expect(
      (jsonDecode(prefs.getString('playback_queue')!) as Map)['positionMs'],
      12000,
    );
    music.dispose();
  });

  testWidgets('播放列表的播放标记随播放状态跳动和暂停', (tester) async {
    final player = QueueIndicatorPlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPlaybackQueue(context, music),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final bars = find.descendant(
      of: find.byKey(const ValueKey('queue_playing_indicator')),
      matching: find.byType(Container),
    );
    double barHeight() => tester.getSize(bars.first).height;
    final initialHeight = barHeight();
    await tester.pump(const Duration(milliseconds: 150));
    expect(barHeight(), isNot(initialHeight));

    player.playerStates.add(PlayerState(false, ProcessingState.ready));
    await tester.pump();
    final pausedHeight = barHeight();
    await tester.pump(const Duration(milliseconds: 150));
    expect(barHeight(), pausedHeight);

    player.playerStates.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 90));
    expect(barHeight(), isNot(pausedHeight));

    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('播放列表双击播放，单击和长按无操作，支持删除', (tester) async {
    final player = DelayedFakePlayer();
    final music = MusicController(
      player: player,
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final tracks = [song('a'), song('b'), song('c')];
    await music.play(tracks.first, songs: tracks);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showPlaybackQueue(context, music, initialIndex: 0),
              child: const Text('打开列表'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开列表'));
    await tester.pumpAndSettle();

    bool isSelected(String title) => tester
        .widget<ListTile>(
          find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
        )
        .selected;
    expect(isSelected('歌曲a'), isTrue);
    expect(isSelected('歌曲b'), isFalse);

    await tester.tap(find.text('歌曲b'));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'a');
    player.pending = Completer<void>();
    await tester.tap(find.text('歌曲b'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲b'));
    await tester.pump();
    expect(music.current?.id, 'b');
    expect(music.resolvingSong?.id, 'b');
    expect(isSelected('歌曲a'), isFalse);
    expect(isSelected('歌曲b'), isTrue);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('歌曲b'),
          matching: find.byType(ListTile),
        ),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    final title = tester.widget<Text>(find.text('歌曲b'));
    expect(
      title.style?.color,
      Theme.of(tester.element(find.text('歌曲b'))).colorScheme.primary,
    );
    player.pending!.complete();
    await tester.pumpAndSettle();
    expect(music.current?.id, 'b');
    expect(isSelected('歌曲a'), isFalse);
    expect(isSelected('歌曲b'), isTrue);
    expect(find.text('歌曲已在播放列表中'), findsNothing);

    player.pending = Completer<void>();
    await tester.tap(find.text('歌曲c'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('歌曲c'));
    await tester.pump();
    expect(isSelected('歌曲c'), isTrue);
    expect(isSelected('歌曲b'), isFalse);
    player.pending!.completeError(Exception('加载失败'));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'c');
    expect(music.playbackError, isNotNull);
    expect(isSelected('歌曲b'), isFalse);
    expect(isSelected('歌曲c'), isTrue);

    await tester.longPress(find.text('歌曲c'));
    await tester.pumpAndSettle();
    expect(find.text('播放'), findsNothing);
    expect(find.text('删除'), findsNothing);
    expect(music.current?.id, 'c');
    expect(music.queue.map((song) => song.id), ['a', 'b', 'c']);

    await tester.tap(find.byTooltip('从播放列表移除').at(1));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(music.queue.map((song) => song.id), ['a', 'c']);
    expect(find.text('歌曲b'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    music.dispose();
  });

  testWidgets('播放列表面板支持查看及清空', (tester) async {
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs.first, songs: songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('播放列表'));
    await tester.pumpAndSettle();
    expect(find.text('播放列表 (2)'), findsOneWidget);
    expect(find.text('歌曲b'), findsOneWidget);
    expect(find.byTooltip('播放模式'), findsNothing);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('清空播放列表？'), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tester.tap(find.text('同时清除当前播放的歌曲'));
    await tester.pumpAndSettle();
    expect(music.queue, hasLength(2));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(music.queue, hasLength(2));
    expect(find.text('歌曲b'), findsOneWidget);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('清空')),
    );
    await tester.pumpAndSettle();
    expect(find.text('播放列表 (1)'), findsOneWidget);
    expect(music.current?.id, 'a');
    expect(find.text('歌曲b'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('小屏幕从播放页清空队列后仍可关闭播放页', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(
      player: FakePlayer(),
      audioCache: UnavailableAudioCache(),
    );
    await music.initialize();
    await music.play(song('a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: music,
            builder: (context, _) => MusicMiniPlayer(music: music),
          ),
        ),
      ),
    );
    await tester.tap(find.text('歌曲a'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('播放列表').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同时清除当前播放的歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('清空')),
    );
    await tester.pumpAndSettle();
    expect(find.text('播放列表为空'), findsOneWidget);
    expect(music.current, isNull);
    Navigator.of(tester.element(find.text('播放列表为空'))).pop();
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放器'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭播放器'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });
}
