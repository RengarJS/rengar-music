import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('备份往返恢复数据并保留不属于备份的设置', () async {
    final library = encodeLocalLibrary([
      LocalPlaylist.favorites,
      const LocalPlaylist(id: '1', name: '歌单'),
    ]);
    SharedPreferences.setMockInitialValues({
      'local_library': library,
      'search_history': ['音乐'],
      'theme_color': 'ocean',
      'desktop_close_action': 'minimize',
      'record_platform_icon': 'hidden',
      'audio_mix_with_others': 'disabled',
      'selected_source_id': 'source',
    });
    final storage = MusicStorage();
    final backup = DataBackup(storage);
    final contents = await backup.export();
    await storage.saveLibrary(encodeLocalLibrary([LocalPlaylist.favorites]));
    await storage.saveSearchHistory(['其他']);
    await (await SharedPreferences.getInstance()).setString(
      'audio_mix_with_others',
      'enabled',
    );
    await (await SharedPreferences.getInstance()).setString(
      'record_platform_icon',
      'visible',
    );
    await (await SharedPreferences.getInstance()).setString(
      'desktop_close_action',
      'quit',
    );
    await backup.restore(backup.parse(contents));
    final prefs = await SharedPreferences.getInstance();
    expect(await storage.readLibrary(), library);
    expect(await storage.readSearchHistory(), ['音乐']);
    expect(prefs.getString('theme_color'), 'ocean');
    expect(prefs.getString('desktop_close_action'), 'minimize');
    expect(prefs.getString('record_platform_icon'), 'hidden');
    expect(prefs.getString('audio_mix_with_others'), 'disabled');
    expect(prefs.getString('selected_source_id'), 'source');
    expect(prefs.containsKey('recent_plays'), isFalse);
  });

  test('拒绝不完整、损坏和未来版本的备份', () async {
    SharedPreferences.setMockInitialValues({
      'search_history': ['保留'],
    });
    final storage = MusicStorage();
    final backup = DataBackup(storage);
    final original = jsonDecode(await backup.export()) as Map<String, dynamic>;
    for (final invalid in [
      {...original, 'version': 2},
      {...original, 'data': {}},
      {
        ...original,
        'data': {
          ...original['data'] as Map,
          'play_counts': '{"version":1,"entries":[{"count":0}]}',
        },
      },
      {
        ...original,
        'data': {
          ...original['data'] as Map,
          'search_history': [123],
        },
      },
      {
        ...original,
        'data': {...original['data'] as Map, 'desktop_close_action': 'invalid'},
      },
      {
        ...original,
        'data': {...original['data'] as Map, 'record_platform_icon': 'invalid'},
      },
      {
        ...original,
        'data': {
          ...original['data'] as Map,
          'audio_mix_with_others': 'invalid',
        },
      },
    ]) {
      expect(() => backup.parse(jsonEncode(invalid)), throwsFormatException);
    }
    expect(await storage.readSearchHistory(), ['保留']);
  });

  test('旧备份不覆盖已有关闭窗口设置', () async {
    SharedPreferences.setMockInitialValues({'desktop_close_action': 'quit'});
    final backup = DataBackup(MusicStorage());
    final old = jsonDecode(await backup.export()) as Map<String, dynamic>;
    (old['data'] as Map).remove('desktop_close_action');
    (old['data'] as Map).remove('record_platform_icon');
    (old['data'] as Map).remove('audio_mix_with_others');
    await backup.restore(backup.parse(jsonEncode(old)));
    expect(
      (await SharedPreferences.getInstance()).getString('desktop_close_action'),
      'quit',
    );
  });

  test('恢复后立即更新内存中的歌单与搜索历史', () async {
    SharedPreferences.setMockInitialValues({});
    final music = MusicController();
    await music.initialize();
    await music.createLocalPlaylist('已备份');
    await music.addSearchHistory('旧搜索');
    final backup = DataBackup(music.storage);
    final contents = await backup.export();
    await music.createLocalPlaylist('待覆盖');
    await music.addSearchHistory('新搜索');
    await backup.restore(backup.parse(contents));
    await music.reloadBackupData();
    expect(music.localPlaylists.map((value) => value.name), ['我喜欢的音乐', '已备份']);
    expect(music.searchHistory, ['旧搜索']);
    music.dispose();
  });
}
