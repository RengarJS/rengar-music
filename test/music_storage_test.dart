import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('同一数据的连续写入按调用顺序保存快照', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = MusicStorage();
    final queue = <String, dynamic>{'version': 1, 'index': 0};
    final first = storage.savePlaybackQueue(queue);
    queue['index'] = 1;
    final second = storage.savePlaybackQueue(queue);
    queue['index'] = 2;

    await Future.wait([first, second]);
    expect(await storage.readPlaybackQueue(), {'version': 1, 'index': 1});
  });
}
