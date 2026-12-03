import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/artwork.dart';
import 'package:rengar_music/features/player_palette.dart';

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
      final colors = extractPlayerPalette(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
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
    final source =
        _colors ??
        [
          theme.colorScheme.primary,
          Color.lerp(theme.colorScheme.primary, Colors.white, .65)!,
        ];
    final foreground = dark ? const Color(0xfff8f7fa) : const Color(0xff201b20);
    final secondary = dark ? const Color(0xffd4cfd6) : const Color(0xff51484f);
    final backgrounds = playerGradientColors(
      source,
      dark: dark,
      textColor: secondary,
    );
    final primary = playerReadableAccent(
      theme.colorScheme.primary,
      backgrounds,
      foreground,
    );
    // Keep overlays in the cover's palette while separating them subtly from
    // the gradient behind them. All samples retain the same text contrast.
    final surface = backgrounds[1];
    final raisedSurface = Color.lerp(
      surface,
      dark ? Colors.black : Colors.white,
      .06,
    )!;
    final shadow = Colors.black.withValues(alpha: dark ? .45 : .18);
    final scheme = theme.colorScheme.copyWith(
      primary: primary,
      onPrimary:
          ThemeData.estimateBrightnessForColor(primary) == Brightness.dark
          ? Colors.white
          : Colors.black,
      onSurface: foreground,
      onSurfaceVariant: secondary,
      surface: surface,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surface,
      surfaceContainer: raisedSurface,
      surfaceContainerHigh: raisedSurface,
      surfaceContainerHighest: raisedSurface,
    );
    final playerTheme = theme.copyWith(
      colorScheme: scheme,
      canvasColor: raisedSurface,
      bottomSheetTheme: theme.bottomSheetTheme.copyWith(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        elevation: 8,
        modalElevation: 8,
        shadowColor: shadow,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: theme.dialogTheme.copyWith(
        backgroundColor: raisedSurface,
        elevation: 8,
        shadowColor: shadow,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: theme.popupMenuTheme.copyWith(
        color: raisedSurface,
        elevation: 6,
        shadowColor: shadow,
        surfaceTintColor: Colors.transparent,
      ),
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
              backgrounds[i].withValues(alpha: widget.opacity),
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
