import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rengar_music/core/music.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

class _Music extends MusicController {
  _Music() : super(player: _Player());
  int attempts = 0;

  @override
  Future<void> retryQueueLoading() async {
    if (++attempts == 1) {
      queueLoadError = 'offline';
      return;
    }
    queueLoadError = null;
    queueCursor = null;
    queue.add(Song(id: '2', title: '2', artist: '', source: 'test'));
  }

  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {
    queueIndex = index;
  }
}

void main() {
  test('分页断网后自动切歌不循环重试，手动下一曲可再次加载', () async {
    final music = _Music()
      ..queue = [Song(id: '1', title: '1', artist: '', source: 'test')]
      ..queueIndex = 0
      ..queueCursor = 'next';
    addTearDown(music.dispose);
    await music.nextTrack();
    await music.nextTrack(automatic: true);
    expect(music.attempts, 1);
    await music.nextTrack();
    expect(music.queueIndex, 1);
  });
}
