import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics.dart';
import 'music.dart';

class DesktopLyricsStyle {
  const DesktopLyricsStyle({
    this.textColor = 0xffffffff,
    this.highlightColor = 0xff56caff,
    this.backgroundColor = 0xff000000,
    this.backgroundOpacity = 0,
    this.fontSize = 28,
    this.lineCount = 2,
    this.horizontalOffset = 0,
    this.locked = false,
  });

  final int textColor;
  final int highlightColor;
  final int backgroundColor;
  final double backgroundOpacity;
  final double fontSize;
  final int lineCount;
  final double horizontalOffset;
  final bool locked;

  DesktopLyricsStyle copyWith({
    int? textColor,
    int? highlightColor,
    int? backgroundColor,
    double? backgroundOpacity,
    double? fontSize,
    int? lineCount,
    double? horizontalOffset,
    bool? locked,
  }) => DesktopLyricsStyle(
    textColor: textColor ?? this.textColor,
    highlightColor: highlightColor ?? this.highlightColor,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    fontSize: fontSize ?? this.fontSize,
    lineCount: lineCount ?? this.lineCount,
    horizontalOffset: horizontalOffset ?? this.horizontalOffset,
    locked: locked ?? this.locked,
  );

  Map<String, dynamic> toJson() => {
    'textColor': textColor,
    'highlightColor': highlightColor,
    'backgroundColor': backgroundColor,
    'backgroundOpacity': backgroundOpacity,
    'fontSize': fontSize,
    'lineCount': lineCount,
    'horizontalOffsetPercent': horizontalOffset,
    'locked': locked,
  };

  static double _horizontalOffsetFromJson(Map<String, dynamic> data) {
    if (data['alternatingLayout'] == false) return 0;
    final offsetPercent = data['horizontalOffsetPercent'];
    if (offsetPercent is num) {
      return offsetPercent.toDouble().clamp(-50, 50).toDouble();
    }
    final legacyOffset = data['horizontalOffset'];
    if (legacyOffset is num) {
      return ((100 + legacyOffset.toDouble()) / 720 * 100)
          .clamp(0, 50)
          .toDouble();
    }
    return 0;
  }

  factory DesktopLyricsStyle.fromJson(Map<String, dynamic> data) =>
      DesktopLyricsStyle(
        textColor: (data['textColor'] as num?)?.toInt() ?? 0xffffffff,
        highlightColor: (data['highlightColor'] as num?)?.toInt() ?? 0xff56caff,
        backgroundColor:
            (data['backgroundColor'] as num?)?.toInt() ?? 0xff000000,
        backgroundOpacity:
            ((data['backgroundOpacity'] as num?)?.toDouble() ?? 0).clamp(0, 1),
        fontSize: ((data['fontSize'] as num?)?.toDouble() ?? 28).clamp(16, 48),
        lineCount: data['lineCount'] == 1 ? 1 : 2,
        locked: data['locked'] == true,
        horizontalOffset: _horizontalOffsetFromJson(data),
      );
}

/// Keeps the native desktop overlay in sync with the existing player.
class DesktopLyrics extends ChangeNotifier {
  DesktopLyrics(this.music, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('rengar_music/desktop_lyrics');

  static const preferenceKey = 'desktop_lyrics_style';
  static const visibilityPreferenceKey = 'desktop_lyrics_visible';
  final MusicController music;
  final MethodChannel _channel;
  final _settingsRequests = StreamController<void>.broadcast();
  StreamSubscription<Duration>? _positions;
  AudioPlayer? _boundPlayer;
  Timer? _progressTimer;
  Timer? _saveTimer;
  bool _visible = false;
  bool _disposed = false;
  bool _changing = false;
  bool _styleChanged = false;
  bool _visibilityChanged = false;
  Future<void> _visibilitySave = Future.value();
  String? _lastPayload;
  DesktopLyricsStyle _style = const DesktopLyricsStyle();
  bool get visible => _visible;
  DesktopLyricsStyle get style => _style;
  Stream<void> get settingsRequests => _settingsRequests.stream;

  void start() {
    _channel.setMethodCallHandler(_handleNative);
    music.addListener(_sync);
    _bindPlayer();
    _progressTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (_visible && music.player.playing) _sync();
    });
  }

  void _bindPlayer() {
    if (_disposed || identical(_boundPlayer, music.player)) return;
    _positions?.cancel();
    _boundPlayer = music.player;
    _positions = music.player.positionStream.listen((_) => _sync());
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final saved = prefs.getString(preferenceKey);
      if (!_styleChanged && saved != null) {
        try {
          final data = jsonDecode(saved);
          if (data is Map<String, dynamic>) {
            _style = DesktopLyricsStyle.fromJson(data);
            notifyListeners();
            if (_visible || _changing) unawaited(_sendStyle());
          }
        } catch (error) {
          debugPrint('Desktop lyrics style: $error');
        }
      }
      if (!_disposed &&
          !_visibilityChanged &&
          prefs.getBool(visibilityPreferenceKey) == true) {
        await _setVisible(true);
      }
    } catch (error) {
      debugPrint('Desktop lyrics settings: $error');
    }
  }

  Future<void> reloadStyle() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final saved = prefs.getString(preferenceKey);
      var style = const DesktopLyricsStyle();
      if (saved != null) {
        final data = jsonDecode(saved);
        if (data is! Map<String, dynamic>) return;
        style = DesktopLyricsStyle.fromJson(data);
      }
      _styleChanged = true;
      _style = style;
      notifyListeners();
      if (_visible || _changing) unawaited(_sendStyle());
    } catch (error) {
      debugPrint('Desktop lyrics style: $error');
    }
  }

  void updateStyle(DesktopLyricsStyle style) {
    _styleChanged = true;
    _style = style;
    notifyListeners();
    if (_visible || _changing) unawaited(_sendStyle());
    _saveTimer?.cancel();
    _saveTimer = Timer(
      const Duration(milliseconds: 250),
      () => unawaited(_save()),
    );
  }

  Future<void> resetToDefaults() async {
    updateStyle(const DesktopLyricsStyle());
    _visibilityChanged = true;
    if (_visible) {
      await _setVisible(false, persist: true);
    } else {
      await _saveVisibility(false);
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, jsonEncode(_style.toJson()));
  }

  Future<void> _handleNative(MethodCall call) async {
    if (_disposed) return;
    switch (call.method) {
      case 'closed':
        if (!_visible) return;
        _visibilityChanged = true;
        _visible = false;
        _lastPayload = null;
        notifyListeners();
        await _saveVisibility(false);
      case 'changeFontSize':
        final delta = call.arguments;
        if (delta is! int || (delta != -1 && delta != 1)) return;
        final size = (_style.fontSize + delta).clamp(16.0, 48.0);
        if (size != _style.fontSize) {
          updateStyle(_style.copyWith(fontSize: size));
        }
      case 'lockChanged':
        final locked = call.arguments;
        if (locked is bool && locked != _style.locked) {
          updateStyle(_style.copyWith(locked: locked));
        }
      case 'openSettings':
        _settingsRequests.add(null);
      default:
        throw MissingPluginException();
    }
  }

  Future<void> toggle() async {
    if (_changing || _disposed) return;
    _visibilityChanged = true;
    await _setVisible(!_visible, persist: true);
  }

  Future<void> _saveVisibility(bool visible) {
    _visibilitySave = _visibilitySave.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(visibilityPreferenceKey, visible);
    });
    return _visibilitySave;
  }

  Future<void> _setVisible(bool visible, {bool persist = false}) async {
    if (_changing || _disposed || visible == _visible) return;
    _changing = true;
    try {
      if (visible) await _sendStyle();
      await _channel.invokeMethod<void>(visible ? 'show' : 'hide');
      if (_disposed) {
        if (visible) await _hide();
        return;
      }
      _visible = visible;
      _lastPayload = null;
      notifyListeners();
      if (visible) _sync();
      if (persist) await _saveVisibility(visible);
    } on PlatformException catch (error) {
      debugPrint('Desktop lyrics: ${error.message}');
    } on MissingPluginException {
      debugPrint('Desktop lyrics are unavailable on this platform');
    } finally {
      _changing = false;
    }
  }

  void _sync() {
    _bindPlayer();
    if (!_visible || _disposed) return;
    final lines = music.lyrics;
    final position = music.player.position + music.lyricsOffset;
    var text = '';
    var next = '';
    int? lineIndex;
    final segments = <Map<String, dynamic>>[];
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
      lineIndex = index;
      if (index < 0) {
        text = music.current!.title;
        next = lines.first.content.split('\n').first;
      } else {
        final line = lines[index];
        text = line.content.split('\n').first;
        if (index + 1 < lines.length) {
          next = lines[index + 1].content.split('\n').first;
        }
        if (line is TimedLyricLine) {
          var start = 0;
          for (var i = 0; i < line.words.length; i++) {
            final word = line.words[i];
            final end =
                word.endTime ??
                (i + 1 < line.words.length
                    ? line.words[i + 1].time
                    : word.time + const Duration(milliseconds: 300));
            final duration = (end - word.time).inMicroseconds;
            final progress = duration <= 0
                ? (position >= word.time ? 1.0 : 0.0)
                : ((position - word.time).inMicroseconds / duration).clamp(
                    0.0,
                    1.0,
                  );
            segments.add({
              'start': start,
              'length': word.text.length,
              'progress': progress,
            });
            start += word.text.length;
          }
        } else {
          segments.add({'start': 0, 'length': text.length, 'progress': 1.0});
        }
      }
    }
    final payload = {
      'text': text,
      'next': next,
      'lineIndex': lineIndex,
      'segments': segments,
    };
    final encoded = jsonEncode(payload);
    if (encoded == _lastPayload) return;
    _lastPayload = encoded;
    unawaited(_invoke('setText', payload));
  }

  Future<void> _sendStyle() => _invoke('setStyle', _style.toJson());

  Future<void> _invoke(String method, Map<String, dynamic> args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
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
      /* The host may already be shutting down. */
    } on MissingPluginException {
      /* The host may already be shutting down. */
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _settingsRequests.close();
    music.removeListener(_sync);
    _positions?.cancel();
    _progressTimer?.cancel();
    _channel.setMethodCallHandler(null);
    if (_saveTimer?.isActive == true) {
      _saveTimer?.cancel();
      unawaited(_save());
    }
    if (_visible) unawaited(_hide());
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
