import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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
    this.alternatingLayout = true,
    this.horizontalOffset = 0,
  });

  final int textColor;
  final int highlightColor;
  final int backgroundColor;
  final double backgroundOpacity;
  final double fontSize;
  final int lineCount;
  final bool alternatingLayout;
  final double horizontalOffset;

  DesktopLyricsStyle copyWith({
    int? textColor,
    int? highlightColor,
    int? backgroundColor,
    double? backgroundOpacity,
    double? fontSize,
    int? lineCount,
    bool? alternatingLayout,
    double? horizontalOffset,
  }) => DesktopLyricsStyle(
    textColor: textColor ?? this.textColor,
    highlightColor: highlightColor ?? this.highlightColor,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    fontSize: fontSize ?? this.fontSize,
    lineCount: lineCount ?? this.lineCount,
    alternatingLayout: alternatingLayout ?? this.alternatingLayout,
    horizontalOffset: horizontalOffset ?? this.horizontalOffset,
  );

  Map<String, dynamic> toJson() => {
    'textColor': textColor,
    'highlightColor': highlightColor,
    'backgroundColor': backgroundColor,
    'backgroundOpacity': backgroundOpacity,
    'fontSize': fontSize,
    'lineCount': lineCount,
    'alternatingLayout': alternatingLayout,
    'horizontalOffset': horizontalOffset,
  };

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
        alternatingLayout: data['alternatingLayout'] as bool? ?? true,
        horizontalOffset: ((data['horizontalOffset'] as num?)?.toDouble() ?? 0)
            .clamp(-100, 200),
      );
}

/// Keeps the native desktop overlay in sync with the existing player.
class DesktopLyrics extends ChangeNotifier {
  DesktopLyrics(this.music, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('rengar_music/desktop_lyrics');

  static const preferenceKey = 'desktop_lyrics_style';
  final MusicController music;
  final MethodChannel _channel;
  final _settingsRequests = StreamController<void>.broadcast();
  StreamSubscription<Duration>? _positions;
  Timer? _progressTimer;
  Timer? _saveTimer;
  bool _visible = false;
  bool _disposed = false;
  bool _changing = false;
  bool _styleChanged = false;
  String? _lastPayload;
  DesktopLyricsStyle _style = const DesktopLyricsStyle();
  bool get visible => _visible;
  DesktopLyricsStyle get style => _style;
  Stream<void> get settingsRequests => _settingsRequests.stream;

  void start() {
    _channel.setMethodCallHandler(_handleNative);
    music.addListener(_sync);
    _positions = music.player.positionStream.listen((_) => _sync());
    _progressTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (_visible && music.player.playing) _sync();
    });
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || _styleChanged) return;
      final saved = prefs.getString(preferenceKey);
      if (saved == null) return;
      final data = jsonDecode(saved);
      if (data is! Map<String, dynamic>) return;
      _style = DesktopLyricsStyle.fromJson(data);
      notifyListeners();
      if (_visible || _changing) unawaited(_sendStyle());
    } catch (error) {
      debugPrint('Desktop lyrics settings: $error');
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

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, jsonEncode(_style.toJson()));
  }

  Future<void> _handleNative(MethodCall call) async {
    if (_disposed) return;
    switch (call.method) {
      case 'closed':
        if (!_visible) return;
        _visible = false;
        _lastPayload = null;
        notifyListeners();
      case 'changeFontSize':
        final delta = call.arguments;
        if (delta is! int || (delta != -1 && delta != 1)) return;
        final size = (_style.fontSize + delta).clamp(16.0, 48.0);
        if (size != _style.fontSize) {
          updateStyle(_style.copyWith(fontSize: size));
        }
      case 'openSettings':
        _settingsRequests.add(null);
      default:
        throw MissingPluginException();
    }
  }

  Future<void> toggle() async {
    if (_changing || _disposed) return;
    _changing = true;
    final visible = !_visible;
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
