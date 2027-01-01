import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('我的页面根据登录状态显示云端记录，下载管理始终可见', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    final music = MusicController(player: _Player());
    final theme = AppThemeController();
    addTearDown(() {
      music.dispose();
      theme.dispose();
      Portal.resetForTest();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicControllerOverrideProvider.overrideWithValue(music),
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.pc,
              operatingSystem: 'test',
              operatingSystemVersion: '',
              isSimulator: true,
            ),
          ),
        ],
        child: MaterialApp(home: MusicHome(themeController: theme)),
      ),
    );
    int selected() => tester
        .widget<MusicSidebarNavigation>(find.byType(MusicSidebarNavigation))
        .selectedIndex;
    expect(selected(), 0);
    final home = tester.element(find.byType(MusicHome));
    openDownloadManagement(home, music);
    await tester.pumpAndSettle();
    expect(selected(), 2);
    Navigator.of(home).pop();
    await tester.pumpAndSettle();
    expect(selected(), 0);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('下载管理'), findsOneWidget);
    expect(find.text('最近播放'), findsNothing);
    expect(find.text('听歌排行'), findsNothing);
    expect(find.text('音乐记录'), findsNothing);

    Portal.session.value = (
      email: 'test@example.com',
      nickname: '',
      token: 'test',
      userId: null,
      expiresAt: null,
    );
    await tester.pump();
    expect(find.text('下载管理'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('听歌排行'), findsOneWidget);

    await tester.tap(find.byTooltip('用户'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('个人中心'));
    await tester.pumpAndSettle();
    expect(find.text('通用'), findsOneWidget);
    expect(find.text('个人中心'), findsNWidgets(2));
    expect(find.text('昵称'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('下载管理'), findsOneWidget);

    Portal.session.value = null;
    await tester.pump();
    expect(find.text('下载管理'), findsOneWidget);
    expect(find.text('最近播放'), findsNothing);
    expect(find.text('听歌排行'), findsNothing);
  });
}
