import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/macos_menu_bar.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends Fake implements AudioPlayer {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final states = StreamController<PlayerState>.broadcast(sync: true);
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.idle;
}

class _Music extends Fake implements MusicController {
  _Music(this.player);
  @override
  _Player player;
  @override
  Song? get current => null;
  @override
  String? get playbackError => null;
  final listeners = <VoidCallback>[];
  @override
  void addListener(VoidCallback listener) => listeners.add(listener);
  @override
  void removeListener(VoidCallback listener) => listeners.remove(listener);
  void notify() {
    for (final listener in List<VoidCallback>.of(listeners)) {
      listener();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('桌面歌词和托盘在播放器重建后切换订阅', () async {
    final oldPlayer = _Player();
    final newPlayer = _Player();
    final music = _Music(oldPlayer);
    final lyrics = DesktopLyrics(music)..start();
    final menu = MacosMenuBar(music)..start();
    expect(oldPlayer.positions.hasListener, isTrue);
    expect(oldPlayer.states.hasListener, isTrue);

    music.player = newPlayer;
    music.notify();
    expect(oldPlayer.positions.hasListener, isFalse);
    expect(oldPlayer.states.hasListener, isFalse);
    expect(newPlayer.positions.hasListener, isTrue);
    expect(newPlayer.states.hasListener, isTrue);

    menu.dispose();
    lyrics.dispose();
    await oldPlayer.positions.close();
    await oldPlayer.states.close();
    await newPlayer.positions.close();
    await newPlayer.states.close();
  });
}
