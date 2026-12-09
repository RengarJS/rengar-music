import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/data_backup.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/features/audio_cache_page.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PageCache extends AudioCache {
  int limit = AudioCache.defaultMaxBytes;

  @override
  int get maxBytes => limit;

  @override
  Future<void> loadLimit({bool reload = false}) async {}

  @override
  Future<void> setLimitMegabytes(int megabytes) async {
    limit = megabytes * AudioCache.bytesPerMegabyte;
  }
}

void main() {
  testWidgets('cache management validates the minimum and confirms clearing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final cache = _PageCache();
    final notifications = GlobalNotificationController();
    addTearDown(cache.dispose);
    addTearDown(notifications.dispose);
    await tester.pumpWidget(
      GlobalNotifications(
        controller: notifications,
        child: MaterialApp(
          home: Scaffold(body: AudioCachePage(cache: cache)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1024'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '499');
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('请输入至少 500 MB 的有效整数'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '500');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(cache.maxBytes, 500 * AudioCache.bytesPerMegabyte);
    await tester.tap(find.text('清空音乐缓存'));
    await tester.pumpAndSettle();
    expect(find.text('清空音乐缓存？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  test('cache limit persists, validates and restores from a backup', () async {
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('cache-limit-test');
    addTearDown(() => directory.delete(recursive: true));
    final cache = AudioCache(directory: () async => directory);
    addTearDown(cache.dispose);
    await cache.loadLimit();
    expect(cache.maxBytes, 1024 * AudioCache.bytesPerMegabyte);
    expect(AudioCache.validLimit('499'), isFalse);
    expect(AudioCache.validLimit('500'), isTrue);
    await cache.setLimitMegabytes(500);
    final backup = DataBackup(MusicStorage());
    final saved = backup.parse(await backup.export());
    expect(saved[AudioCache.preferenceKey], '500');
    final legacy = jsonDecode(await backup.export()) as Map<String, dynamic>;
    (legacy['data'] as Map).remove(AudioCache.preferenceKey);
    expect(
      backup.parse(jsonEncode(legacy)),
      isNot(contains(AudioCache.preferenceKey)),
    );
    (legacy['data'] as Map)[AudioCache.preferenceKey] = '499';
    expect(() => backup.parse(jsonEncode(legacy)), throwsFormatException);
    await cache.setLimitMegabytes(2048);
    await backup.restore(saved);
    await cache.reloadLimit();
    expect(cache.maxBytes, 500 * AudioCache.bytesPerMegabyte);

    final anotherCache = AudioCache(directory: () async => directory);
    addTearDown(anotherCache.dispose);
    await anotherCache.loadLimit();
    expect(anotherCache.maxBytes, 500 * AudioCache.bytesPerMegabyte);
  });

  test(
    'evicts least recently used files while preserving the current file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audio-cache-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final cache = AudioCache(directory: () async => directory, maxBytes: 10);
      addTearDown(cache.dispose);

      final first = await cache.fileFor(['first']);
      await first.writeAsBytes(List.filled(4, 1));
      final second = await cache.fileFor(['second']);
      await second.writeAsBytes(List.filled(4, 2));
      final secondMime = File('${second.path}.mime');
      await secondMime.writeAsString('x');
      await first.setLastModified(DateTime(2020));
      await second.setLastModified(DateTime(2021));
      await secondMime.setLastModified(DateTime(2021));

      // Reusing the first file makes the second file the oldest.
      await cache.fileFor(['first']);
      final third = await cache.fileFor(['third']);
      await third.writeAsBytes(List.filled(4, 3));
      await cache.fileFor(['third']);

      expect(await first.exists(), isTrue);
      expect(await second.exists(), isFalse);
      expect(await secondMime.exists(), isFalse);
      expect(await third.exists(), isTrue);

      // An oversized current track is retained until another track is selected.
      await third.writeAsBytes(List.filled(12, 3));
      await cache.fileFor(['third']);
      expect(await third.exists(), isTrue);
      await cache.fileFor(['fourth']);
      expect(await third.exists(), isFalse);
    },
  );
}
