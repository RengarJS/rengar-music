import 'dart:async';
import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/record_icon_preference.dart';
import 'package:rengar_music/features/platform_widgets.dart';

class _RotationClock {
  Duration _elapsed = Duration.zero;
  Duration? _startedAt;
  bool _playing = false;

  void setPlaying(bool playing) {
    if (_playing == playing) return;
    _playing = playing;
    if (playing) {
      _startedAt = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    } else {
      _elapsed +=
          SchedulerBinding.instance.currentSystemFrameTimeStamp - _startedAt!;
      _startedAt = null;
    }
  }

  double get turns =>
      ((_elapsed +
                  (_startedAt == null
                      ? Duration.zero
                      : SchedulerBinding.instance.currentSystemFrameTimeStamp -
                            _startedAt!))
              .inMicroseconds %
          const Duration(seconds: 18).inMicroseconds) /
      const Duration(seconds: 18).inMicroseconds;
}

final _rotationClocks = Expando<_RotationClock>();

/// Rotates artwork in phase with other artwork for the same player.
class RotatingArtwork extends StatefulWidget {
  const RotatingArtwork({super.key, required this.player, required this.child});

  final AudioPlayer player;
  final Widget child;

  @override
  State<RotatingArtwork> createState() => _RotatingArtworkState();
}

class _RotatingArtworkState extends State<RotatingArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation;
  late _RotationClock _clock;
  StreamSubscription<PlayerState>? _subscription;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
    _bindPlayer();
  }

  void _bindPlayer() {
    _clock = _rotationClocks[widget.player] ??= _RotationClock();
    _rotation.value = _clock.turns;
    _updatePlaying(
      widget.player.playing &&
          widget.player.processingState == ProcessingState.ready,
    );
    _subscription = widget.player.playerStateStream.listen((state) {
      _updatePlaying(
        state.playing && state.processingState == ProcessingState.ready,
      );
    });
  }

  void _updatePlaying(bool playing) {
    _clock.setPlaying(playing);
    if (_playing == playing && (playing ? _rotation.isAnimating : true)) {
      return;
    }
    _playing = playing;
    _rotation.value = _clock.turns;
    if (playing) {
      _rotation.repeat();
    } else {
      _rotation.stop();
    }
  }

  @override
  void didUpdateWidget(covariant RotatingArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _subscription?.cancel();
      _playing = false;
      _rotation.stop();
      _bindPlayer();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    key: const ValueKey('record_rotation'),
    turns: _rotation,
    child: widget.child,
  );
}

/// A turntable driven by the existing player's state.
class RecordArtwork extends StatefulWidget {
  const RecordArtwork({
    super.key,
    required this.player,
    required this.artwork,
    this.sourceId,
  });

  final AudioPlayer player;
  final Widget artwork;
  final String? sourceId;

  @override
  State<RecordArtwork> createState() => _RecordArtworkState();
}

class _RecordArtworkState extends State<RecordArtwork> {
  StreamSubscription<PlayerState>? _subscription;
  bool _playing = false;
  bool _showPlatformIcon = true;
  int _preferenceRevision = 0;

  @override
  void initState() {
    super.initState();
    RecordIconPreference.changes.addListener(_loadPreference);
    _loadPreference();
    _bindPlayer();
  }

  Future<void> _loadPreference() async {
    final revision = ++_preferenceRevision;
    final visible = await RecordIconPreference.load();
    if (mounted && revision == _preferenceRevision) {
      setState(() => _showPlatformIcon = visible);
    }
  }

  void _togglePlatformIcon() {
    _preferenceRevision++;
    setState(() => _showPlatformIcon = !_showPlatformIcon);
    unawaited(RecordIconPreference.save(_showPlatformIcon));
  }

  void _bindPlayer() {
    _playing =
        widget.player.playing &&
        widget.player.processingState == ProcessingState.ready;
    _subscription = widget.player.playerStateStream.listen((state) {
      final playing =
          state.playing && state.processingState == ProcessingState.ready;
      if (_playing != playing && mounted) setState(() => _playing = playing);
    });
  }

  @override
  void didUpdateWidget(covariant RecordArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _subscription?.cancel();
      _bindPlayer();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    RecordIconPreference.changes.removeListener(_loadPreference);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.maxWidth;
      final discSize = size * .78;
      return Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            left: (size - discSize) / 2,
            bottom: 0,
            width: discSize,
            height: discSize,
            child: Semantics(
              label: _showPlatformIcon ? '隐藏平台图标' : '显示平台图标',
              button: true,
              child: GestureDetector(
                key: const ValueKey('record_icon_toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: _togglePlatformIcon,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0x44000000),
                        blurRadius: size * .035,
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      RotatingArtwork(
                        player: widget.player,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const Positioned.fill(
                              child: CustomPaint(painter: _VinylPainter()),
                            ),
                            SizedBox(
                              width: discSize * .69,
                              height: discSize * .69,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xff101014),
                                    width: size * .01,
                                  ),
                                ),
                                child: ClipOval(child: widget.artwork),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_showPlatformIcon)
                        Container(
                          key: const ValueKey('record_platform_icon'),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          child: ClipOval(
                            child: PlatformIcon(
                              id: widget.sourceId,
                              size: discSize * .085,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Transform.translate(
                offset: Offset(0, -size * .055),
                child: AnimatedRotation(
                  key: const ValueKey('record_tonearm'),
                  turns: _playing ? 0 : -.085,
                  alignment: const Alignment(0, -.88),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeInOut,
                  child: const CustomPaint(painter: _TonearmPainter()),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _VinylPainter extends CustomPainter {
  const _VinylPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xff202024),
            Color(0xff08080a),
            Color(0xff29292e),
            Color(0xff050506),
          ],
          stops: [0, .63, .90, 1],
        ).createShader(Offset.zero & size),
    );
    final groove = Paint()
      ..color = const Color(0x0affffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7;
    for (var factor = .69; factor < .97; factor += .025) {
      canvas.drawCircle(center, radius * factor, groove);
    }
    canvas.drawCircle(
      center,
      radius - .5,
      Paint()
        ..color = const Color(0xff050506)
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TonearmPainter extends CustomPainter {
  const _TonearmPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width;
    final pivot = Offset(scale * .5, scale * .06);
    final path = Path()
      ..moveTo(pivot.dx, pivot.dy)
      ..lineTo(scale * .55, scale * .27)
      ..quadraticBezierTo(scale * .56, scale * .30, scale * .58, scale * .32)
      ..lineTo(scale * .68, scale * .405);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0x22000000)
        ..strokeWidth = scale * .027
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xfff5f5f6)
        ..strokeWidth = scale * .017
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    canvas.save();
    canvas.translate(scale * .68, scale * .405);
    canvas.rotate(math.atan2(.085, .10));
    final head = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(scale * .025, 0),
        width: scale * .085,
        height: scale * .032,
      ),
      Radius.circular(scale * .007),
    );
    canvas.drawRRect(head, Paint()..color = const Color(0xfff5f5f6));
    final tip = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(scale * .074, 0),
        width: scale * .048,
        height: scale * .046,
      ),
      Radius.circular(scale * .008),
    );
    canvas.drawRRect(tip, Paint()..color = const Color(0xfff5f5f6));
    canvas.drawLine(
      Offset(scale * .067, -scale * .013),
      Offset(scale * .067, scale * .013),
      Paint()
        ..color = const Color(0xffa3a3aa)
        ..strokeWidth = scale * .004,
    );
    canvas.drawLine(
      Offset(scale * .08, -scale * .013),
      Offset(scale * .08, scale * .013),
      Paint()
        ..color = const Color(0xffa3a3aa)
        ..strokeWidth = scale * .004,
    );
    canvas.restore();
    canvas.drawCircle(
      pivot,
      scale * .047,
      Paint()..color = const Color(0x44000000),
    );
    canvas.drawCircle(
      pivot,
      scale * .029,
      Paint()..color = const Color(0xfff5f5f6),
    );
    canvas.drawCircle(
      pivot,
      scale * .011,
      Paint()..color = const Color(0xffbfc0c6),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
