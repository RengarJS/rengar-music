import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';

/// Colors the player from the same image provider used by the artwork itself.
class PlayerBackground extends StatefulWidget {
  const PlayerBackground({
    super.key,
    required this.coverUrl,
    required this.child,
    this.opacity = 1,
    this.adaptSystemUi = true,
  });

  final String? coverUrl;
  final Widget child;
  final double opacity;
  final bool adaptSystemUi;

  @override
  State<PlayerBackground> createState() => _PlayerBackgroundState();
}

class _PlayerBackgroundState extends State<PlayerBackground> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  List<Color>? _colors;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadCover();
  }

  @override
  void didUpdateWidget(PlayerBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl) _loadCover();
  }

  void _loadCover() {
    _detach();
    final generation = ++_generation;
    _colors = null;
    final url = widget.coverUrl?.trim();
    if (url == null || url.isEmpty) return;
    try {
      final stream = artworkImageProvider(url)
          .resolve(createLocalImageConfiguration(context));
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          stream.removeListener(listener);
          if (identical(_stream, stream)) {
            _stream = null;
            _listener = null;
          }
          _extract(info, generation);
        },
        onError: (Object error, StackTrace? stackTrace) {
          stream.removeListener(listener);
          if (identical(_stream, stream)) {
            _stream = null;
            _listener = null;
          }
        },
      );
      _stream = stream;
      _listener = listener;
      stream.addListener(listener);
    } catch (_) {
      // An invalid or unavailable cover uses the theme fallback.
    }
  }

  Future<void> _extract(ImageInfo info, int generation) async {
    ui.Image? sample;
    try {
      const size = 48.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        info.image,
        Rect.fromLTWH(
          0,
          0,
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        ),
        const Rect.fromLTWH(0, 0, size, size),
        Paint()..filterQuality = FilterQuality.low,
      );
      final picture = recorder.endRecording();
      try {
        sample = await picture.toImage(size.toInt(), size.toInt());
      } finally {
        picture.dispose();
      }
      final bytes = await sample.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) return;
      final pixels = bytes.buffer.asUint8List();
      final buckets = <int, List<int>>{};
      for (var i = 0; i < pixels.length; i += 4) {
        if (pixels[i + 3] < 128) continue;
        final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
        final key = (r ~/ 32 << 6) | (g ~/ 32 << 3) | (b ~/ 32);
        final bucket = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
        bucket[0]++;
        bucket[1] += r;
        bucket[2] += g;
        bucket[3] += b;
      }
      final sorted = buckets.values.toList()
        ..sort((a, b) => b[0].compareTo(a[0]));
      final colors = <Color>[];
      for (final bucket in sorted) {
        final color = Color.fromARGB(
          255,
          bucket[1] ~/ bucket[0],
          bucket[2] ~/ bucket[0],
          bucket[3] ~/ bucket[0],
        );
        if (colors.every(
          (other) =>
              (color.r - other.r).abs() +
                  (color.g - other.g).abs() +
                  (color.b - other.b).abs() >
              .22,
        )) {
          colors.add(color);
        }
        if (colors.length == 3) break;
      }
      if (mounted && generation == _generation && colors.isNotEmpty) {
        setState(() => _colors = colors);
      }
    } catch (_) {
      // Decoding failures also fall back to the theme colors.
    } finally {
      sample?.dispose();
      info.dispose();
    }
  }

  void _detach() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _generation++;
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = dark ? const Color(0xff101014) : Colors.white;
    final source =
        _colors ??
        [
          theme.colorScheme.primary,
          Color.lerp(theme.colorScheme.primary, Colors.white, .65)!,
        ];
    Color background(int index) =>
        Color.lerp(base, source[index % source.length], dark ? .24 : .22)!;
    final foreground = dark ? const Color(0xfff8f7fa) : const Color(0xff201b20);
    final secondary = dark ? const Color(0xffd4cfd6) : const Color(0xff51484f);
    final scheme = theme.colorScheme.copyWith(
      onSurface: foreground,
      onSurfaceVariant: secondary,
    );
    final playerTheme = theme.copyWith(
      colorScheme: scheme,
      textTheme: theme.textTheme.apply(
        bodyColor: foreground,
        displayColor: foreground,
      ),
      iconTheme: theme.iconTheme.copyWith(color: secondary),
    );
    final content = AnimatedContainer(
      key: const ValueKey('player_background'),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            for (var i = 0; i < 3; i++)
              background(i).withValues(alpha: widget.opacity),
          ],
        ),
      ),
      child: Theme(data: playerTheme, child: widget.child),
    );
    if (!widget.adaptSystemUi) return content;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: content,
    );
  }
}
