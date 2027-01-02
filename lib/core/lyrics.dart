class LyricLine {
  const LyricLine({required this.time, required this.content});

  final Duration time;
  final String content;
}

class TimedLyricWord {
  const TimedLyricWord({required this.text, required this.time, this.endTime});

  final String text;
  final Duration time;
  final Duration? endTime;
}

class TimedLyricLine extends LyricLine {
  TimedLyricLine({
    required super.time,
    required super.content,
    required this.words,
  });

  final List<TimedLyricWord> words;
}

/// Converts a plugin's structured lyric document to lyric lines.
List<LyricLine> parsePluginLyrics(Map<String, dynamic> document) {
  final lines = document['lines'];
  if (lines is! List) return [];
  final offset = (document['offsetMs'] as num?)?.toInt() ?? 0;
  final result = <LyricLine>[];
  for (final value in lines) {
    if (value is! Map) continue;
    final words = value['words'] is List ? value['words'] as List : const [];
    final firstTimedWord = words
        .whereType<Map>()
        .where((word) => word['startTimeMs'] is num)
        .firstOrNull;
    final start = value['startTimeMs'] is num
        ? (value['startTimeMs'] as num).toInt()
        : (firstTimedWord?['startTimeMs'] as num?)?.toInt();
    if (start == null) continue;
    final text =
        value['text'] is String && (value['text'] as String).trim().isNotEmpty
        ? value['text'] as String
        : words
              .whereType<Map>()
              .map(
                (word) => word['text'] is String ? word['text'] as String : '',
              )
              .join();
    if (text.trim().isEmpty) continue;
    String alternative(String field, String singular) {
      final entries = value[field];
      if (entries is List) {
        for (final entry in entries) {
          if (entry is Map &&
              entry['text'] is String &&
              (entry['text'] as String).trim().isNotEmpty) {
            return (entry['text'] as String).trim();
          }
        }
      }
      if (value[singular] is String) return (value[singular] as String).trim();
      return words
          .whereType<Map>()
          .map(
            (word) => word[singular] is String ? word[singular] as String : '',
          )
          .join()
          .trim();
    }

    final translation = alternative('translations', 'translation');
    final romanization = alternative('romanizations', 'romanization');
    final time = Duration(milliseconds: (start + offset).clamp(0, 1 << 53));
    final content = [
      text.trim(),
      if (romanization.isNotEmpty) romanization,
      if (translation.isNotEmpty) translation,
    ].join('\n');
    final timedWords = <TimedLyricWord>[];
    for (final word in words) {
      if (word is! Map ||
          word['text'] is! String ||
          word['startTimeMs'] is! num) {
        timedWords.clear();
        break;
      }
      final startMs = (word['startTimeMs'] as num).toInt();
      final endMs = word['endTimeMs'] is num
          ? (word['endTimeMs'] as num).toInt()
          : word['durationMs'] is num
          ? startMs + (word['durationMs'] as num).toInt()
          : null;
      timedWords.add(
        TimedLyricWord(
          text: word['text'] as String,
          time: Duration(milliseconds: (startMs + offset).clamp(0, 1 << 53)),
          endTime: endMs != null && endMs > startMs
              ? Duration(milliseconds: (endMs + offset).clamp(0, 1 << 53))
              : null,
        ),
      );
    }
    if (timedWords.isNotEmpty &&
        timedWords.map((word) => word.text).join() == text.trim()) {
      result.add(
        TimedLyricLine(time: time, content: content, words: timedWords),
      );
    } else {
      result.add(LyricLine(time: time, content: content));
    }
  }
  result.sort((a, b) => a.time.compareTo(b.time));
  return result;
}
