import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/record_artwork.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecordTestPlayer extends AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
}

class SynchronizedTestPlayer extends RecordTestPlayer {
  bool active = false;

  @override
  bool get playing => active;

  void setPlaying(bool playing) {
    active = playing;
    states.add(PlayerState(playing, ProcessingState.ready));
  }
}

void main() {
  testWidgets('唱片平台图标默认显示，点击切换并保存', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final player = RecordTestPlayer();
    Widget app(String source) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 220,
            height: 220,
            child: RecordArtwork(
              player: player,
              sourceId: source,
              artwork: const ColoredBox(color: Colors.red),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app('wy'));
    await tester.pumpAndSettle();
    expect(tester.widget<PlatformIcon>(find.byType(PlatformIcon)).id, 'wy');
    await tester.tap(find.byKey(const ValueKey('record_icon_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('record_platform_icon')), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getString('record_platform_icon'),
      'hidden',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app('tx'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('record_platform_icon')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('record_icon_toggle')));
    await tester.pumpAndSettle();
    expect(tester.widget<PlatformIcon>(find.byType(PlatformIcon)).id, 'tx');
    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(player.states.close());
    unawaited(player.dispose());
  });

  testWidgets('不同位置的封面同步旋转，并在暂停和恢复后保持同步', (tester) async {
    final player = SynchronizedTestPlayer();
    var showSecond = false;
    Widget app() => MaterialApp(
      home: Column(
        children: [
          RotatingArtwork(
            key: const ValueKey('first'),
            player: player,
            child: const SizedBox(width: 40, height: 40),
          ),
          if (showSecond)
            RotatingArtwork(
              key: const ValueKey('second'),
              player: player,
              child: const SizedBox(width: 40, height: 40),
            ),
        ],
      ),
    );
    double angle(String key) => tester
        .widget<RotationTransition>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(RotationTransition),
          ),
        )
        .turns
        .value;

    await tester.pumpWidget(app());
    player.setPlaying(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 3));
    showSecond = true;
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 16));
    expect(angle('first'), closeTo(angle('second'), .002));

    player.setPlaying(false);
    await tester.pump();
    final paused = angle('first');
    expect(paused, closeTo(angle('second'), .002));
    await tester.pump(const Duration(seconds: 2));
    expect(angle('first'), paused);

    player.setPlaying(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 1));
    expect(angle('first'), greaterThan(paused));
    expect(angle('first'), closeTo(angle('second'), .002));
    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(player.states.close());
    unawaited(player.dispose());
  });

  testWidgets('唱片跟随播放状态旋转和暂停，唱臂随之移动', (tester) async {
    SharedPreferences.setMockInitialValues({});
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
