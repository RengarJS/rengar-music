import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/home.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

Map<String, dynamic> _item(String kind, String id, String title) => {
  'kind': kind,
  'id': id,
  'title': title,
  'provider': 'tone',
};

Map<String, dynamic> _group(
  String id,
  String title,
  List<Map<String, dynamic>> children,
) => {'id': id, 'title': title, 'children': children};

void main() {
  Future<_DynamicDiscoveryMusic> pumpHome(
    WidgetTester tester,
    DeviceType type,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final music = _DynamicDiscoveryMusic();
    addTearDown(music.dispose);
    final theme = AppThemeController();
    addTearDown(theme.dispose);
    final notifications = GlobalNotificationController();
    addTearDown(notifications.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            AppDeviceInfo(
              type: type,
              operatingSystem: type == DeviceType.pc ? 'macos' : 'ios',
              operatingSystemVersion: '15.0',
            ),
          ),
          musicControllerOverrideProvider.overrideWithValue(music),
        ],
        child: MaterialApp(
          builder: (context, child) => GlobalNotifications(
            controller: notifications,
            child: child ?? const SizedBox.shrink(),
          ),
          home: MusicHome(themeController: theme),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return music;
  }

  void checkDuoSetting(WidgetTester tester) {
    final label = find.text('iphone duo播放页');
    expect(
      find.widgetWithIcon(SwitchListTile, Icons.view_carousel_outlined),
      findsOneWidget,
    );
    expect(tester.getTopLeft(label).dx, tester.getTopLeft(find.text('主题色')).dx);
  }

  testWidgets('手机设置逐页进入并返回一级列表', (tester) async {
    await pumpHome(tester, DeviceType.mobile);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    checkDuoSetting(tester);
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(find.text('导入音源'), findsOneWidget);
    expect(find.text('主题色'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('主题色'), findsOneWidget);
  });

  testWidgets('电脑空发现页居中限宽，缩窄后场景卡片换行', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    await pumpHome(tester, DeviceType.pc);
    final banner = tester.getRect(
      find.byKey(const ValueKey('discovery_empty_state')),
    );
    expect(banner.width, 880);
    expect(banner.top, greaterThan(180));
    double row(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(row('慢一点'), row('享受独处'));
    await tester.binding.setSurfaceSize(const Size(640, 480));
    await tester.pumpAndSettle();
    expect(row('慢一点'), lessThan(row('享受独处')));
  });

  testWidgets('平板小窗口保留双栏并切换通用和音源', (tester) async {
    await tester.binding.setSurfaceSize(const Size(640, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester, DeviceType.pad);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    checkDuoSetting(tester);
    expect(find.text('主题色'), findsOneWidget);
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(find.text('导入音源'), findsOneWidget);
    await tester.tap(find.text('通用'));
    await tester.pumpAndSettle();
    expect(find.text('主题色'), findsOneWidget);
  });

  testWidgets('导入、更新与删除音源时发现页同步刷新', (tester) async {
    final music = await pumpHome(tester, DeviceType.pc);
    expect(find.byKey(const ValueKey('discovery_empty_state')), findsOneWidget);
    expect(find.text('音乐，让每一刻更动听'), findsOneWidget);

    // 进入 设置 -> 音源与音质，使发现页位于路由栈下方
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    checkDuoSetting(tester);
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();

    final detail = find.text('导入音源');
    final menu = find.text('通用').first;
    expect(tester.getCenter(menu).dx, lessThan(tester.getCenter(detail).dx));
    final position = tester.getCenter(menu);
    Navigator.of(tester.element(detail)).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('三级详情')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(menu), position);
    expect(find.text('三级详情'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);

    // 1. 首次导入音源（先进入仅支持搜索的旧版本，再更新为支持发现的新版本）
    music.applySource(version: '1.0.0', discoverable: false);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('discovery_empty_state')), findsNothing);
    expect(find.text('音乐，让每一刻更动听'), findsNothing);
    expect(find.text('当前平台暂无歌单能力'), findsOneWidget);
    expect(music.discoveryRequests, 0);

    // 2. 更新音源，即使 providerId 不变且曾先收到中间通知，发现页也会刷新并拉取发现内容
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();

    music.applySource(version: '2.0.0', discoverable: true);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('当前平台暂无歌单能力'), findsNothing);
    expect(find.text('发现歌单 v2.0.0'), findsOneWidget);
    expect(find.text('插件歌单区域'), findsOneWidget);
    expect(find.text('热门'), findsNothing);
    expect(find.text('暂无榜单'), findsNothing);
    expect(music.discoveryRequests, 1);

    // 3. 再次更新音源（同 providerId），发现页重新拉取新版本内容
    final reassembly = tester.binding.reassembleApplication();
    await tester.pump();
    await reassembly;
    await tester.pumpAndSettle();
    expect(music.discoveryRequests, 2);
    music.applySource(version: '3.0.0', discoverable: true);
    await tester.pumpAndSettle();
    expect(find.text('发现歌单 v3.0.0'), findsOneWidget);
    expect(music.discoveryRequests, 3);

    // 4. 删除音源后恢复为未导入状态
    music.clearSources();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('discovery_empty_state')), findsOneWidget);
    expect(find.text('音乐，让每一刻更动听'), findsOneWidget);
  });
}

class _DynamicDiscoveryMusic extends MusicController {
  _DynamicDiscoveryMusic() : super(player: _Player());

  int discoveryRequests = 0;

  void applySource({required String version, required bool discoverable}) {
    final provider = PluginProvider(
      id: 'tone',
      name: '测试平台',
      capabilities: ['search', if (discoverable) 'discover', 'playlist.detail'],
    );
    sources = [
      MusicSource(
        id: 'demo',
        name: '测试音源',
        version: version,
        author: '',
        pluginId: 'demo',
        platforms: [provider],
      ),
    ];
    // 模拟源码更新中途出现一次通知，再更新 providers
    notifyListeners();
    searchProviders = [provider];
    recommendationProviders = discoverable ? [provider] : [];
    selectedProvider = 'tone';
    notifyListeners();
  }

  void clearSources() {
    sources = [];
    searchProviders = [];
    recommendationProviders = [];
    selectedProvider = null;
    notifyListeners();
  }

  @override
  Future<List<Map<String, dynamic>>> discover(String providerId) async {
    discoveryRequests++;
    final version = selectedSource?.version ?? '';
    return [
      _group('p', '插件歌单区域', [
        _item('playlist', 'p-$version', '发现歌单 v$version'),
      ]),
    ];
  }
}
