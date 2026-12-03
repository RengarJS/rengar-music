import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/macos_menu_bar.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  bool playingNow = false;
  ProcessingState state = ProcessingState.ready;

  @override
  bool get playing => playingNow;
  @override
  ProcessingState get processingState => state;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;

  void update(bool playing, ProcessingState processingState) {
    playingNow = playing;
    state = processingState;
    states.add(PlayerState(playing, processingState));
  }

  @override
  Future<void> dispose() async {
    await states.close();
    await super.dispose();
  }
}

class _Music extends MusicController {
  _Music(_Player player) : super(player: player);

  final actions = <String>[];
  bool favorite = false;

  void setCurrent(Song? song) {
    current = song;
    notifyListeners();
  }

  @override
  bool isFavorite(Song song) => favorite;
  @override
  Future<void> togglePlayback() async => actions.add('toggle');
  @override
  Future<void> previousTrack() async => actions.add('previous');
  @override
  Future<void> nextTrack({bool automatic = false}) async => actions.add('next');
  @override
  Future<void> addSongToPlaylist(String id, Song song) async {
    actions.add(id);
    favorite = true;
    notifyListeners();
  }
}

const _song = Song(
  id: '1',
  title: '歌曲',
  artist: '歌手',
  source: 'source',
  sourceId: 'plugin',
  album: '',
  duration: Duration.zero,
  raw: {},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('rengar_music/macos_menu_bar_test');
  const lyricsChannel = MethodChannel('rengar_music/desktop_lyrics_test');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'menu follows playback and dispatches controls and favorite once',
    () async {
      final states = <Map<Object?, Object?>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setState') {
          states.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      });
      final player = _Player();
      final music = _Music(player);
      final lyricCalls = <String>[];
      messenger.setMockMethodCallHandler(lyricsChannel, (call) async {
        lyricCalls.add(call.method);
        return null;
      });
      final lyrics = DesktopLyrics(music, channel: lyricsChannel)..start();
      final menu = MacosMenuBar(music, desktopLyrics: lyrics, channel: channel)
        ..start();

      Future<void> action(String name) async {
        final result = Completer<ByteData?>();
        messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall(name)),
          result.complete,
        );
        codec.decodeEnvelope((await result.future)!);
      }

      await Future<void>.delayed(Duration.zero);
      expect(states.last, {
        'hasSong': false,
        'isPlaying': false,
        'isFavorite': false,
        'lyricsVisible': false,
        'lyricsAvailable': true,
      });
      await action('nextTrack');
      expect(music.actions, isEmpty);
      await action('toggleDesktopLyrics');
      expect(lyricCalls, contains('show'));
      expect(states.last['lyricsVisible'], isTrue);
      await lyrics.toggle();
      expect(lyricCalls, contains('hide'));
      expect(states.last['lyricsVisible'], isFalse);

      music.setCurrent(_song);
      player.update(true, ProcessingState.ready);
      await Future<void>.delayed(Duration.zero);
      expect(states.last, {
        'hasSong': true,
        'isPlaying': true,
        'isFavorite': false,
        'lyricsVisible': false,
        'lyricsAvailable': true,
      });
      for (final name in [
        'togglePlayback',
        'previousTrack',
        'nextTrack',
        'addFavorite',
        'addFavorite',
      ]) {
        await action(name);
      }
      expect(music.actions, [
        'toggle',
        'previous',
        'next',
        LocalPlaylist.favoritesId,
      ]);
      expect(states.last['isFavorite'], isTrue);
      player.update(true, ProcessingState.completed);
      await Future<void>.delayed(Duration.zero);
      expect(states.last['isPlaying'], isFalse);

      menu.dispose();
      lyrics.dispose();
      music.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(lyricsChannel, null);
    },
  );
}
