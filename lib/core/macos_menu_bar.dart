import 'dart:async';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/portal.dart';

/// Bridges desktop status menus to the same controller as the app UI.
class MacosMenuBar {
  MacosMenuBar(this.music, {this.desktopLyrics, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('rengar_music/macos_menu_bar');

  final MusicController music;
  final DesktopLyrics? desktopLyrics;
  final MethodChannel _channel;
  StreamSubscription<PlayerState>? _playerStates;
  AudioPlayer? _boundPlayer;
  bool _disposed = false;
  ({bool hasSong, bool isPlaying, bool isFavorite, bool lyricsVisible})?
  _lastState;

  void start() {
    _channel.setMethodCallHandler(_handleAction);
    music.addListener(_syncState);
    desktopLyrics?.addListener(_syncState);
    _syncState();
  }

  void _syncState() {
    if (_disposed) return;
    if (!identical(_boundPlayer, music.player)) {
      _playerStates?.cancel();
      _boundPlayer = music.player;
      _playerStates = music.player.playerStateStream.listen(
        (_) => _syncState(),
      );
    }
    final song = music.current;
    final state = (
      hasSong: song != null,
      isPlaying:
          music.playbackError == null &&
          music.player.playing &&
          music.player.processingState != ProcessingState.completed,
      isFavorite: song != null && music.isFavorite(song),
      lyricsVisible: desktopLyrics?.visible ?? false,
    );
    if (state == _lastState) return;
    _lastState = state;
    unawaited(_sendState(state));
  }

  Future<void> _sendState(
    ({bool hasSong, bool isPlaying, bool isFavorite, bool lyricsVisible}) state,
  ) async {
    try {
      await _channel.invokeMethod<void>('setState', {
        'hasSong': state.hasSong,
        'isPlaying': state.isPlaying,
        'isFavorite': state.isFavorite,
        'lyricsVisible': state.lyricsVisible,
        'lyricsAvailable': desktopLyrics != null,
      });
    } on MissingPluginException {
      // The native menu is unavailable in tests and unsupported embedders.
    }
  }

  Future<void> _handleAction(MethodCall call) async {
    if (call.method == 'toggleDesktopLyrics') {
      await desktopLyrics?.toggle();
      return;
    }
    final song = music.current;
    if (song == null) return;
    switch (call.method) {
      case 'togglePlayback':
        await music.togglePlayback();
      case 'previousTrack':
        await music.previousTrack();
      case 'nextTrack':
        await music.nextTrack();
      case 'addFavorite':
        if (Portal.isLoggedIn && !music.isFavorite(song)) {
          await music.addSongToPlaylist(LocalPlaylist.favoritesId, song);
        }
      default:
        throw MissingPluginException('Unknown menu action: ${call.method}');
    }
  }

  void dispose() {
    _disposed = true;
    music.removeListener(_syncState);
    desktopLyrics?.removeListener(_syncState);
    _playerStates?.cancel();
    _channel.setMethodCallHandler(null);
  }
}
