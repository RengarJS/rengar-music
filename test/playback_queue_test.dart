import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_test.dart' show FakePlayer;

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

class TimedFakePlayer extends FakePlayer {
  final durations = StreamController<Duration?>.broadcast();

  @override
  Duration? get duration => const Duration(minutes: 3, seconds: 45);

  @override
  Stream<Duration?> get durationStream => durations.stream;

  @override
  Future<void> dispose() async {
    await durations.close();
    await super.dispose();
  }
}

class QueueTestController extends MusicController {
  QueueTestController(FakePlayer player) : super(player: player);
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
    final music = MusicController(player: player);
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

  test('播放模式在自动和手动切歌时保持一致，随机播放可返回历史', () async {
    final player = FakePlayer();
    final music = MusicController(player: player);
    await music.initialize();
    final songs = [song('a'), song('b'), song('c')];
    await music.play(songs[2], songs: songs);
    await music.nextTrack(automatic: true);
    expect(music.current?.id, 'c');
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

  test('设置次数后每首歌播放指定次数，切歌和恢复时保留正确进度', () async {
    final player = FakePlayer();
    final music = MusicController(player: player);
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs.first, songs: songs);
    music.setPlaybackCount(3);
    await music.nextTrack(automatic: true);
    expect(player.seekCount, 1);
    expect(music.current?.id, 'a');
    await flush();

    final restoredPlayer = FakePlayer();
    final restored = MusicController(player: restoredPlayer);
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

  testWidgets('播放页提供播放方式、次数设置和标题旁的喜欢按钮', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(player: FakePlayer());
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
    await tester.pumpAndSettle();
    expect(find.text('随机播放'), findsOneWidget);
    expect(find.text('顺序播放'), findsOneWidget);
    expect(find.text('单曲循环'), findsOneWidget);
    expect(find.text('列表循环'), findsNothing);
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
    expect(
      tester.getTopLeft(find.byTooltip('更多')).dx,
      greaterThan(tester.getTopLeft(find.byTooltip('取消喜欢')).dx),
    );
    expect(find.text('添加到歌单'), findsNothing);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('更多操作'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('更多操作')).dy,
      greaterThan(tester.view.physicalSize.height / 2),
    );
    await tester.tap(find.text('添加到歌单'));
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
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到歌单'));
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
    final restored = MusicController(player: FakePlayer());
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

  testWidgets('更多面板可选择倍速并显示当前选择', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = SpeedFakePlayer();
    final music = MusicController(player: player);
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
    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    expect(find.text('0.25x'), findsOneWidget);
    expect(find.text('0.75x'), findsOneWidget);
    expect(find.text('1.75x'), findsOneWidget);
    await tester.tap(find.text('0.25x'));
    await tester.pumpAndSettle();
    expect(player.speed, 0.25);
    expect(find.text('0.25x'), findsOneWidget);
    expect(find.text('更多操作'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.0x').last);
    await tester.pumpAndSettle();
    expect(player.speed, 1);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('定时关闭支持快捷、自定义、取消，并在关闭播放页后暂停', (tester) async {
    final player = FakePlayer();
    final music = MusicController(player: player);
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
          greaterThan(tester.getTopLeft(find.text('定时关闭')).dx),
        );
      }
      await tester.tap(find.text('定时关闭'));
      await tester.pumpAndSettle();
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

  testWidgets('播放页显示并更新当前进度和总时长', (tester) async {
    final player = TimedFakePlayer();
    final music = MusicController(player: player);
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

  test('恢复队列、模式和进度，不自动播放并在继续时解析', () async {
    final player = FakePlayer();
    final music = MusicController(player: player);
    await music.initialize();
    final songs = [song('a'), song('b')];
    await music.play(songs[1], songs: songs);
    music.setPlaybackMode(PlaybackMode.shuffle);
    player.playbackPositions.add(const Duration(seconds: 23));
    await flush();
    await music.togglePlayback();
    final restoredPlayer = FakePlayer();
    final restored = MusicController(player: restoredPlayer);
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
    final music = MusicController(player: FakePlayer());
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
    final music = MusicController(player: FakePlayer());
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

  testWidgets('播放列表面板支持查看、切换模式及清空', (tester) async {
    final music = MusicController(player: FakePlayer());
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
    await tester.tap(find.byTooltip('播放模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('随机播放').last);
    await tester.pumpAndSettle();
    expect(music.playbackMode, PlaybackMode.shuffle);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('播放列表为空'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });

  testWidgets('小屏幕从播放页清空队列后仍可关闭播放页', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final music = MusicController(player: FakePlayer());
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
    expect(find.text('播放列表为空'), findsOneWidget);
    Navigator.of(tester.element(find.text('播放列表为空'))).pop();
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放器'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭播放器'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    music.dispose();
  });
}
