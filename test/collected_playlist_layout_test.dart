import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/playlist_card.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Music extends Fake implements MusicController {
  _Music()
    : cloudPlaylists = [
        for (final (id, provider) in [('1', 'wy'), ('2', 'tx'), ('3', 'other')])
          LocalPlaylist(
            id: id,
            kind: 'collected',
            name: '歌单$id',
            remotePlaylist: PlaylistEntry.fromPlugin({
              'id': id,
              'provider': provider,
              'title': '歌单$id',
              if (id == '1') 'trackCount': 12,
              if (id == '2') 'trackCount': 0,
            }, 'source'),
          ),
      ];

  @override
  final List<LocalPlaylist> cloudPlaylists;
  @override
  List<LocalPlaylist> get localPlaylists => [
    LocalPlaylist.local,
    ...cloudPlaylists,
  ];
  @override
  bool get cloudLoading => false;
  @override
  String? get cloudError => null;
}

void main() {
  testWidgets('收藏歌单使用封面卡片、平台标识，支持窄屏和长按操作', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    addTearDown(Portal.resetForTest);
    await Portal.acceptLogin({
      'id': 1,
      'email': 'test@example.com',
      'token': 'token',
    });
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [320.0, 768.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            key: ValueKey(width),
            home: Scaffold(
              body: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    padding: const EdgeInsets.only(top: 60, bottom: 20),
                  ),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: LocalPlaylists(
                        music: _Music(),
                        wideLayout: width > 600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PlaylistCard), findsNWidgets(3));
      expect(find.text('12'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(
        tester.getTopRight(find.text('12')).dx,
        lessThan(tester.getTopLeft(find.byType(SongPlatformBadge).first).dx),
      );
      expect(
        find.descendant(
          of: find.byType(PlaylistCard).at(2),
          matching: find.text('0'),
        ),
        findsNothing,
      );
      expect(
        tester.getTopLeft(find.byType(PlaylistCard).first).dy -
            tester.getBottomLeft(find.text('收藏歌单')).dy,
        8,
      );
      final columns = width == 320
          ? 2
          : width == 768
          ? 3
          : 6;
      expect(
        tester.getSize(find.byType(PlaylistCard).first).width,
        closeTo((width - 48 - 16 * (columns - 1)) / columns, 0.01),
      );
      expect(
        tester.getTopLeft(find.byType(PlaylistCard).at(0)).dy,
        tester.getTopLeft(find.byType(PlaylistCard).at(1)).dy,
      );
      expect(
        tester
            .widgetList<SongPlatformBadge>(find.byType(SongPlatformBadge))
            .map((b) => b.id),
        containsAll(['wy', 'tx']),
      );
      final first = tester.getTopLeft(find.byType(PlaylistCard).first);
      final third = tester.getTopLeft(find.byType(PlaylistCard).at(2));
      if (width == 320) {
        expect(third.dy, greaterThan(first.dy));
        expect(third.dx, first.dx);
      } else {
        expect(third.dy, first.dy);
      }
      expect(
        tester
            .widgetList<SongPlatformBadge>(find.byType(SongPlatformBadge))
            .map((b) => b.id),
        contains('other'),
      );
      expect(tester.takeException(), isNull);
    }
    await tester.longPress(find.byType(PlaylistCard).first);
    await tester.pumpAndSettle();
    expect(find.text('删除歌单'), findsOneWidget);
  });
}
