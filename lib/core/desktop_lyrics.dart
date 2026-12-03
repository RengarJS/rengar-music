import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'music.dart';

/// Keeps the native desktop overlay in sync with the existing player.
class DesktopLyrics extends ChangeNotifier {
  DesktopLyrics(this.music, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('rengar_music/desktop_lyrics');

  final MusicController music;
  final MethodChannel _channel;
  StreamSubscription<Duration>? _positions;
  bool _visible = false;
  bool _disposed = false;
  bool _changing = false;
  String? _lastText;
  bool get visible => _visible;

  void start() {
    music.addListener(_sync);
    _positions = music.player.positionStream.listen((_) => _sync());
  }

  Future<void> toggle() async {
    if (_changing || _disposed) return;
    _changing = true;
    final visible = !_visible;
    try {
      await _channel.invokeMethod<void>(visible ? 'show' : 'hide');
      if (_disposed) {
        if (visible) await _hide();
        return;
      }
      _visible = visible;
      _lastText = null;
      notifyListeners();
      if (visible) _sync();
    } on PlatformException catch (error) {
      debugPrint('Desktop lyrics: ${error.message}');
    } on MissingPluginException {
      debugPrint('Desktop lyrics are unavailable on this platform');
    } finally {
      _changing = false;
    }
  }

  void _sync() {
    if (!_visible || _disposed) return;
    final lines = music.lyrics;
    final position = music.player.position + music.lyricsOffset;
    String text;
    if (music.current == null) {
      text = '暂无播放';
    } else if (music.lyricsLoading) {
      text = '正在加载歌词…';
    } else if (lines.isEmpty) {
      text = music.lyricsError?.isNotEmpty == true
          ? music.lyricsError!
          : '暂无歌词';
    } else {
      var index = -1;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].time > position) break;
        index = i;
      }
      text = index < 0 ? music.current!.title : lines[index].content;
    }
    if (text == _lastText) return;
    _lastText = text;
    unawaited(_sendText(text));
  }

  Future<void> _sendText(String text) async {
    try {
      await _channel.invokeMethod<void>('setText', {'text': text});
    } on PlatformException catch (error) {
      debugPrint('Desktop lyrics: ${error.message}');
    } on MissingPluginException {
      // The native host is absent in tests.
    }
  }

  Future<void> _hide() async {
    try {
      await _channel.invokeMethod<void>('hide');
    } on PlatformException {
      // The host may already be shutting down.
    } on MissingPluginException {
      // The host may already be shutting down.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    music.removeListener(_sync);
    _positions?.cancel();
    if (_visible) {
      unawaited(_hide());
    }
    super.dispose();
  }
}

class DesktopLyricsScope extends InheritedWidget {
  const DesktopLyricsScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final DesktopLyrics? controller;

  static DesktopLyrics? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DesktopLyricsScope>()
      ?.controller;

  @override
  bool updateShouldNotify(DesktopLyricsScope oldWidget) =>
      controller != oldWidget.controller;
}
