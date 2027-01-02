import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/lyrics.dart';

void main() {
  test('keeps timed words and displays romanization before translation', () {
    final line = parsePluginLyrics({
      'lines': [
        {
          'startTimeMs': 1234,
          'words': [
            {'text': '猫', 'startTimeMs': 1234, 'durationMs': 300},
          ],
          'romanization': 'neko',
          'translation': '猫咪',
        },
      ],
    }).single;
    expect(line.content, '猫\nneko\n猫咪');
    expect((line as TimedLyricLine).words.single.endTime?.inMilliseconds, 1534);
  });
}
