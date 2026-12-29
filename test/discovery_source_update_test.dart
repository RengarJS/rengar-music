import 'package:rengar_music/core/plugin_runtime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/plugin_manifest.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/page_navigation.dart';
import 'package:rengar_music/features/desktop_title_bar.dart';
import 'package:rengar_music/features/platform_widgets.dart';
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
  test('导入和列表按同一平台的能力区分插件类型', () {
    PluginProvider platform(List<String> capabilities) =>
        PluginProvider(id: 'tone', name: 'Tone', capabilities: capabilities);
    expect(
      pluginType([
        platform(['search']),
      ]),
      '数据插件',
    );
    expect(
      pluginType([
        platform(['music.resolve']),
      ]),
      '功能插件',
    );
    expect(
      pluginType([
        platform(['discover', 'music.resolve']),
      ]),
      '功能插件',
    );
    expect(
      pluginType([
        platform(['music.resolve', 'search', 'lyrics.get', 'discover']),
      ]),
      '完整插件',
    );
  });

  Future<_DynamicDiscoveryMusic> pumpHome(
    WidgetTester tester,
    DeviceType type, {
    Brightness? brightness,
    DesktopNavigation? navigation,
    bool titleBar = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final music = _DynamicDiscoveryMusic();
    addTearDown(music.dispose);
    final theme = AppThemeController();
    addTearDown(theme.dispose);
    final notifications = GlobalNotificationController();
    addTearDown(notifications.dispose);

    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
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
          navigatorObservers: [?navigation],
          theme: brightness == null
              ? null
              : buildAppTheme(AppThemeColor.lavender, brightness),
          builder: (context, child) => GlobalNotifications(
            controller: notifications,
            child: titleBar
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          padding: const EdgeInsets.only(
                            top: desktopTitleBarHeight,
                          ),
                        ),
                        child: child!,
                      ),
                      DesktopTitleBar(
                        isMacOS: type == DeviceType.pc,
                        isPad: type == DeviceType.pad,
                        navigation: navigation,
                        controlsVisible: visible,
                        onPointerActivity: () {},
                      ),
                    ],
                  )
                : child ?? const SizedBox.shrink(),
          ),
          home: navigation == null
              ? MusicHome(themeController: theme)
              : DesktopNavigationScope(
                  navigation: navigation,
                  child: MusicHome(themeController: theme),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return music;
  }

  Future<void> checkPlaybackSettings(
    WidgetTester tester, {
    bool mobile = false,
  }) async {
    expect(find.text('播放页样式'), findsNothing);
    await tester.tap(find.text('播放管理'));
    await tester.pumpAndSettle();
    expect(find.text('播放页样式'), findsOneWidget);
    expect(find.text('5 秒'), findsOneWidget);
    await tester.tap(find.text('自动隐藏按钮'));
    await tester.pumpAndSettle();
    expect(find.text('无操作后隐藏'), findsNothing);
    await tester.tap(find.text('自动隐藏按钮'));
    await tester.pumpAndSettle();
    if (mobile) {
      await tester.pageBack();
    } else {
      await tester.tap(find.text('通用').first);
    }
    await tester.pumpAndSettle();
  }

  test('多个音源可同时启用，手动开启优先，关闭后回退', () async {
    final music = _DynamicDiscoveryMusic();
    addTearDown(music.dispose);
    MusicSource source(String id) => MusicSource(
      id: id,
      pluginId: id,
      name: id,
      version: '1',
      author: '',
      platforms: const [
        PluginProvider(
          id: 'tone',
          name: 'Tone',
          capabilities: ['search', 'music.resolve'],
        ),
      ],
    );
    final a = source('a'), b = source('b');
    music.sources = [a, b];
    await music.enableSource(b, false);
    await music.enableSource(b, true);
    expect(music.enabledSources, [a, b]);
    expect(music.selectedSource, b);
    await music.enableSource(b, false);
    expect(music.selectedSource, a);
  });

  testWidgets('只有发现时点击搜索提示未配置', (tester) async {
    final music = await pumpHome(tester, DeviceType.pc);
    music.applySource(version: '1', discoverable: true);
    music.searchProviders = [];
    music.refreshPlugins();
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索插件未配置').first);
    await tester.pump();
    expect(find.text('搜索插件未配置'), findsWidgets);
    expect(find.byType(EditableText), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('插件管理同列展示音源和适配器，仅音源显示开关', (tester) async {
    final music = await pumpHome(tester, DeviceType.mobile);
    music.sources = [
      const MusicSource(
        id: '1',
        pluginId: 'demo',
        name: '示例音源',
        version: '1',
        author: '',
        adapterId: 'tone.adapter',
      ),
      const MusicSource(
        id: '2',
        pluginId: 'tone.adapter',
        name: 'Tone 适配器',
        version: '1',
        author: '',
        isAdapter: true,
      ),
    ];
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('插件管理'));
    await tester.pumpAndSettle();
    expect(find.text('示例音源'), findsOneWidget);
    expect(find.text('适配器：Tone 适配器（tone.adapter）'), findsOneWidget);
    expect(find.text('Tone 适配器'), findsOneWidget);
    expect(find.text('协议适配器'), findsOneWidget);
    expect(find.byKey(const ValueKey('plugin-switch-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('plugin-switch-2')), findsNothing);
  });

  testWidgets('音质管理只展示可设置的平台', (tester) async {
    final music = await pumpHome(tester, DeviceType.mobile);
    music.applySource(version: '1', discoverable: false);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('插件管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据插件'));
    await tester.pumpAndSettle();
    expect(find.textContaining('搜索（单曲）'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('插件操作'));
    await tester.pumpAndSettle();
    expect(find.text('音质管理'), findsNothing);
    expect(find.text('禁用插件'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('plugin-switch-demo'));
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(find.text('当前'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(music.selectedSource, isNull);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(find.text('已禁用'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(music.selectedSource, isNull);
    music.sources.first.platforms.add(
      const PluginProvider(
        id: 'audio',
        name: '播放平台',
        capabilities: ['music.resolve'],
        qualities: ['low', 'high'],
        qualityNames: {'low': '标准', 'high': '高清'},
      ),
    );
    music.refreshPlugins();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('插件操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音质管理'));
    await tester.pumpAndSettle();
    expect(find.text('播放平台'), findsOneWidget);
    expect(find.text('测试平台'), findsNothing);
    expect(find.text('高清'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('播放平台'), findsNothing);
  });

  testWidgets('手机主页显示底部导航而设置使用默认布局', (tester) async {
    await pumpHome(tester, DeviceType.mobile);
    final bar = find.byType(NavigationBar);
    expect(tester.getSize(bar).height, 60);
    final glass = tester.widget<AppGlass>(
      find.ancestor(of: bar, matching: find.byType(AppGlass)),
    );
    expect(glass.clear, isTrue);
    expect(glass.radius, 22);
    expect(glass.panel, isFalse);
    final indicator = tester.widget<AppGlass>(
      find.byKey(const ValueKey('mobile_glass_indicator')),
    );
    expect(indicator.clear, isTrue);
    expect(indicator.capsules, hasLength(1));
    final theme = NavigationBarTheme.of(tester.element(bar));
    expect(
      theme.iconTheme!.resolve({WidgetState.selected})!.color,
      theme.iconTheme!.resolve({})!.color,
    );
    expect(
      theme.labelTextStyle!.resolve({WidgetState.selected})!.color,
      theme.labelTextStyle!.resolve({})!.color,
    );
    expect(find.byType(MusicSidebarNavigation), findsNothing);
    await tester.tap(find.text("我的"));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('液态玻璃'));
    await tester.tap(find.text('液态玻璃'));
    await tester.pumpAndSettle();
    expect(find.text('启用液态玻璃'), findsOneWidget);
    expect(find.text('模糊强度'), findsOneWidget);
  });

  for (final type in [DeviceType.pc, DeviceType.pad, DeviceType.mobile]) {
    testWidgets('$type 歌单和我的仅手机显示页内搜索栏', (tester) async {
      await pumpHome(tester, type);
      for (final tab in ['歌单', '我的']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(
          find.byType(MusicSearchBar),
          type == DeviceType.mobile ? findsOneWidget : findsNothing,
        );
      }
      expect(find.byTooltip('设置'), findsOneWidget);
    });

    testWidgets('$type 歌单路由连续进入时仅电脑保留侧栏', (tester) async {
      await pumpHome(tester, type);
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      for (final title in ['全部歌单', '歌单详情']) {
        navigator.push(desktopNavbarRoute(builder: (_) => Text(title)));
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
        expect(
          find.byType(MusicSidebarNavigation),
          type == DeviceType.pc ? findsOneWidget : findsNothing,
        );
      }
      if (type == DeviceType.pc) {
        await tester.tap(find.text('我的'));
        await tester.pumpAndSettle();
        expect(find.text('最近播放'), findsOneWidget);
      }
    });

    testWidgets('$type 我的子页仅在电脑保留侧栏', (tester) async {
      await pumpHome(tester, type);
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('最近播放'));
      await tester.pumpAndSettle();
      expect(
        find.byType(NavbarLayout),
        type == DeviceType.pc ? findsOneWidget : findsNothing,
      );
      if (type == DeviceType.pc) {
        await tester.tap(find.text('歌单'));
        await tester.pumpAndSettle();
        expect(find.text('我的歌单'), findsOneWidget);
      }
    });
  }

  testWidgets('手机设置逐页进入并返回一级列表', (tester) async {
    await pumpHome(tester, DeviceType.mobile);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byType(DefaultLayout), findsOneWidget);
    expect(find.byType(NavbarLayout), findsNothing);
    await checkPlaybackSettings(tester, mobile: true);
    await tester.tap(find.text('插件管理'));
    await tester.pumpAndSettle();
    expect(find.text('导入插件'), findsOneWidget);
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
    final navigation = DesktopNavigation();
    addTearDown(navigation.dispose);
    await pumpHome(
      tester,
      DeviceType.pad,
      navigation: navigation,
      titleBar: true,
    );
    expect(
      tester.getCenter(find.byType(MusicSearchBar)),
      const Offset(320, 24),
    );
    expect(find.byKey(const ValueKey('windows_title_drag_area')), findsNothing);
    expect(find.byTooltip('关闭窗口'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byType(DefaultLayout), findsOneWidget);
    expect(find.byType(NavbarLayout), findsNothing);
    await checkPlaybackSettings(tester);
    expect(find.text('主题色'), findsOneWidget);
    await tester.tap(find.text('液态玻璃'));
    await tester.pumpAndSettle();
    expect(find.text('启用液态玻璃'), findsOneWidget);
    expect(find.text('主题色'), findsNothing);
    await tester.tap(find.text('插件管理'));
    await tester.pumpAndSettle();
    expect(find.text('导入插件'), findsOneWidget);
    await tester.tap(find.text('通用').first);
    await tester.pumpAndSettle();
    expect(find.text('主题色'), findsOneWidget);
  });

  testWidgets('电脑发现页仅在顶栏显示搜索并可切换平台', (tester) async {
    final navigation = DesktopNavigation();
    addTearDown(navigation.dispose);
    await tester.binding.setSurfaceSize(const Size(640, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final music = await pumpHome(
      tester,
      DeviceType.pc,
      navigation: navigation,
      titleBar: true,
    );
    expect(find.byType(MusicSidebarNavigation), findsOneWidget);
    expect(tester.getTopLeft(find.byType(IndexedStack).first).dy, 0);
    final bar = find.byType(MusicSearchBar);
    expect(bar, findsOneWidget);
    expect(tester.getCenter(bar), const Offset(320, 24));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('discovery_empty_state'))).dy,
      desktopTitleBarHeight + 16,
    );
    music.applySource(version: '2.0.0', discoverable: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    expect(find.byType(PlatformOption), findsWidgets);
    expect(
      find.ancestor(
        of: find.byType(PlatformOption),
        matching: find.byWidgetPredicate((w) => w is AppGlass && w.panel),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(PlatformOption).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'first');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(music.searchQuery, 'first');
    expect(find.byType(MusicSearchBar), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'second');
    await tester.tap(find.descendant(of: bar, matching: find.byTooltip('搜索')));
    await tester.pumpAndSettle();
    expect(music.searchQuery, 'second');
  });

  testWidgets('电脑顶栏搜索可切换标题并从设置页提交', (tester) async {
    final navigation = DesktopNavigation();
    addTearDown(navigation.dispose);
    final music = await pumpHome(
      tester,
      DeviceType.pc,
      navigation: navigation,
      titleBar: true,
    );
    music.applySource(version: '1', discoverable: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    final title = find.byKey(const ValueKey('desktop_page_title'));
    final field = find.byType(MusicSearchBar);
    final reveal = find.ancestor(of: field, matching: find.byType(Align)).first;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(title, findsOneWidget);
    expect(
      tester.getSize(reveal).width / tester.getSize(field).width,
      inExclusiveRange(0.2, 0.8),
    );
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(title, findsOneWidget);
    await tester.tap(find.byTooltip('展开搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(title, findsOneWidget);
    expect(
      tester.getSize(reveal).width / tester.getSize(field).width,
      inExclusiveRange(0.2, 0.8),
    );
    await tester.pumpAndSettle();
    expect(title, findsNothing);
    await tester.enterText(find.byType(TextField), 'test');
    await tester.tap(find.byTooltip('收起搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(title, findsOneWidget);
    expect(field, findsOneWidget);
    await tester.tap(find.byTooltip('展开搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byTooltip('收起搜索'));
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    await tester.tap(find.byTooltip('展开搜索'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MusicSearchBar),
        matching: find.byTooltip('搜索'),
      ),
    );
    await tester.pumpAndSettle();
    expect(title, findsNothing);
    expect(music.searchQuery, 'test');
    expect(find.byType(MusicSearchBar), findsOneWidget);
  });

  testWidgets('桌面返回和前进恢复设置分栏', (tester) async {
    final navigation = DesktopNavigation();
    addTearDown(navigation.dispose);
    await pumpHome(tester, DeviceType.pc, navigation: navigation);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('液态玻璃'));
    await tester.pumpAndSettle();
    expect(find.text('启用液态玻璃'), findsOneWidget);

    navigation.back();
    await tester.pumpAndSettle();
    expect(find.text('主题色'), findsOneWidget);
    navigation.forward();
    await tester.pumpAndSettle();
    expect(find.text('启用液态玻璃'), findsOneWidget);

    navigation.back();
    await tester.pumpAndSettle();
    navigation.back();
    await tester.pumpAndSettle();
    navigation.forward();
    await tester.pumpAndSettle();
    navigation.forward();
    await tester.pumpAndSettle();
    expect(find.text('启用液态玻璃'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('平板设置在 ${brightness.name} 主题下保留双栏与可读选中状态', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHome(tester, DeviceType.pad, brightness: brightness);
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();

      final menu = find.widgetWithText(ListTile, '通用');
      final selected = tester.widget<ListTile>(menu);
      final scheme = Theme.of(tester.element(menu)).colorScheme;
      expect(scheme.brightness, brightness);
      expect(selected.selected, isTrue);
      expect(selected.selectedColor, scheme.primary);
      expect(selected.selectedTileColor, scheme.surfaceContainerHighest);
      final foreground = scheme.primary.computeLuminance();
      final background = scheme.surfaceContainerHighest.computeLuminance();
      final contrast = (foreground > background)
          ? (foreground + .05) / (background + .05)
          : (background + .05) / (foreground + .05);
      expect(contrast, greaterThanOrEqualTo(3));
      expect(
        tester.getCenter(menu).dx,
        lessThan(tester.getCenter(find.text('主题色')).dx),
      );

      await tester.tap(find.text('插件管理'));
      await tester.pumpAndSettle();
      expect(find.text('导入插件'), findsOneWidget);
      await tester.tap(find.text('通用').first);
      await tester.pumpAndSettle();
      expect(find.text('主题色'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('导入、更新与删除音源时发现页同步刷新', (tester) async {
    final music = await pumpHome(tester, DeviceType.pc);
    expect(find.byKey(const ValueKey('discovery_empty_state')), findsOneWidget);
    expect(find.text('音乐，让每一刻更动听'), findsOneWidget);

    // 进入 设置 -> 插件管理，使发现页位于路由栈下方
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byType(DefaultLayout), findsOneWidget);
    expect(find.byType(NavbarLayout), findsNothing);
    await checkPlaybackSettings(tester);
    await tester.tap(find.text('插件管理'));
    await tester.pumpAndSettle();

    final detail = find.text('导入插件');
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

    // 1. 首次导入插件（先进入仅支持搜索的旧版本，再更新为支持发现的新版本）
    music.applySource(version: '1.0.0', discoverable: false);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('discovery_empty_state')), findsNothing);
    expect(find.text('音乐，让每一刻更动听'), findsNothing);
    expect(find.text('发现插件未配置'), findsOneWidget);
    expect(music.discoveryRequests, 0);

    // 2. 更新音源，即使 providerId 不变且曾先收到中间通知，发现页也会刷新并拉取发现内容
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('插件管理'));
    await tester.pumpAndSettle();

    music.applySource(version: '2.0.0', discoverable: true);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('发现插件未配置'), findsNothing);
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

  void refreshPlugins() => notifyListeners();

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
  Future<List<Map<String, dynamic>>> discover(
    String providerId, {
    PluginCancellationToken? cancellationToken,
  }) async {
    discoveryRequests++;
    final version = browsingSource?.version ?? '';
    return [
      _group('p', '插件歌单区域', [
        _item('playlist', 'p-$version', '发现歌单 v$version'),
      ]),
    ];
  }
}
