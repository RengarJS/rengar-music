import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/carplay.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';

class _Music extends Fake implements MusicController {
  @override
  final localPlaylists = [
    LocalPlaylist.favorites,
    LocalPlaylist(
      id: 'online',
      name: '在线歌单',
      remotePlaylist: PlaylistEntry.fromPlugin({
        'id': '1',
        'provider': 'test',
        'title': '在线歌单',
      }, 'test'),
    ),
  ];
  @override
  Future<(List<Song>, String?)> playlistSongs(
    PlaylistEntry playlist, {
    Object? cancellationToken,
    String? cursor,
  }) async {
    return cursor == null
        ? (queue.take(2).toList(), 'next')
        : ([queue.last], null);
  }

  @override
  List<Song> queue = [
    for (final id in ['a', 'b', 'c'])
      Song(id: id, title: id, artist: 'artist', source: 'local'),
  ];
  @override
  Song? current;
  @override
  String? get playbackError => null;
  @override
  Future<void> playQueueIndex(int index, {Duration? position}) async {
    current = queue[index];
  }
}

void main() {
  test('CarPlay 收藏歌单按游标翻页，末页不再显示下一页', () async {
    final library = CarPlayLibrary(_Music());
    final lists = await library.browse('lists', 0, 2);
    final key = lists.single['list'] as String;
    final first = await library.browse(key, 0, 2);
    expect(first.last['offset'], 2);
    final last = await library.browse(key, 2, 2);
    expect(last.map((row) => row['title']), ['上一页', 'c']);
    expect((await library.browse('list:favorites', 0, 2)), isEmpty);
  });

  test('CarPlay 翻页、队列重排和失效选项', () async {
    final music = _Music();
    final library = CarPlayLibrary(music);
    final first = await library.browse('queue', 0, 2);
    expect(first.last['offset'], 2);
    final token = first.first['token'] as int;
    music.queue = music.queue.reversed.toList();
    expect(await library.play(token), isTrue);
    expect(music.current?.id, 'a');
    final last = await library.browse('queue', 2, 2);
    expect(last.first['offset'], 0);
    expect(last.last['playing'], true);
    expect(await library.play(token), isFalse);
    music.queue.clear();
    expect(await library.play(last.last['token'] as int), isFalse);
  });
}
