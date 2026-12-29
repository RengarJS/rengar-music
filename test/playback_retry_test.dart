import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';

void main() {
  test('retry connection loss on each second through second five', () {
    final lost = PlayerException(-1005, null, 0);
    var elapsed = Duration.zero;
    for (var second = 1; second <= 5; second++) {
      elapsed += connectionRetryDelay(lost, elapsed)!;
      expect(elapsed, Duration(seconds: second));
      elapsed += const Duration(milliseconds: 250);
    }
    expect(connectionRetryDelay(lost, const Duration(seconds: 5)), isNull);
    expect(connectionRetryDelay(lost, elapsed), isNull);
    expect(
      connectionRetryDelay(PlayerException(-11828, null, 0), Duration.zero),
      isNull,
    );
  });
}
