import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/record_artwork.dart';

class RecordTestPlayer extends AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
}

void main() {
  testWidgets('唱片跟随播放状态旋转和暂停，唱臂随之移动', (tester) async {
    final player = RecordTestPlayer();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              height: 220,
              child: RecordArtwork(
                player: player,
                artwork: const ColoredBox(color: Colors.red),
              ),
            ),
          ),
        ),
      ),
    );
    final rotation = find.byKey(const ValueKey('record_rotation'));
    final arm = find.byKey(const ValueKey('record_tonearm'));
    double angle() => tester.widget<RotationTransition>(rotation).turns.value;
    expect(tester.widget<AnimatedRotation>(arm).turns, isNot(0));
    expect(angle(), 0);

    player.states.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 1));
    final rotating = angle();
    expect(rotating, greaterThan(0));
    expect(tester.widget<AnimatedRotation>(arm).turns, 0);

    player.states.add(PlayerState(false, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(angle(), rotating);
    expect(tester.widget<AnimatedRotation>(arm).turns, isNot(0));
    player.states.add(PlayerState(true, ProcessingState.ready));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 1));
    expect(angle(), greaterThan(rotating));
    player.states.add(PlayerState(true, ProcessingState.completed));
    await tester.pump();
    expect(tester.widget<AnimatedRotation>(arm).turns, isNot(0));
    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(player.states.close());
    unawaited(player.dispose());
  });
}
