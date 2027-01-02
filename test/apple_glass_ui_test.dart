import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/core/mobile_pickers.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:rengar_music/features/home.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_icons/solar_icons.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  @override
  Future<void> dispose() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    GlassSettings.current.value = const GlassSettings(enabled: true);
  });

  tearDown(() {
    GlassSettings.current.value = const GlassSettings(enabled: true);
    Portal.resetForTest();
  });

  testWidgets('统一玻璃弹窗、按钮和交互控件在深浅主题及玻璃开关下均正常渲染与交互', (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final enabled in [true, false]) {
        GlassSettings.current.value = GlassSettings(enabled: enabled);
        var switchValue = false;
        var checked = false;
        var segment = 1;
        var primaryClicks = 0;
        var secondaryClicks = 0;
        var destructiveClicks = 0;
        var ghostClicks = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              deviceInfoProvider.overrideWithValue(
                const AppDeviceInfo(
                  type: DeviceType.pc,
                  operatingSystem: 'macos',
                  operatingSystemVersion: '',
                  isSimulator: true,
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildAppTheme(AppThemeColor.springGreen, brightness),
              home: StatefulBuilder(
                builder: (context, setState) => Scaffold(
                  body: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      AppSection(
                        title: '外观与交互',
                        footer: '统一的 Apple 液态玻璃组件',
                        children: [
                          AppSwitchRow(
                            leading: const SettingsIconBadge(
                              icon: SolarIconsBold.layers,
                              color: Color(0xff4ba0b8),
                            ),
                            title: const Text('测试开关'),
                            value: switchValue,
                            onChanged: (v) => setState(() => switchValue = v),
                          ),
                          AppListRow(
                            title: const Text('分段控制'),
                            trailing: AppSegmentedControl<int>(
                              options: const [
                                (value: 1, label: '单行'),
                                (value: 2, label: '双行'),
                              ],
                              selected: segment,
                              onChanged: (v) => setState(() => segment = v),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: AppCheckRow(
                              label: '记住选择',
                              value: checked,
                              onChanged: (v) => setState(() => checked = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          GlassButton.primary(
                            onPressed: () => primaryClicks++,
                            label: const Text('主要操作'),
                          ),
                          GlassButton.secondary(
                            onPressed: () => secondaryClicks++,
                            label: const Text('次要操作'),
                          ),
                          GlassButton.destructive(
                            onPressed: () => destructiveClicks++,
                            label: const Text('删除'),
                          ),
                          GlassButton.ghost(
                            onPressed: () => ghostClicks++,
                            label: const Text('取消'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      GlassAlertDialog(
                        title: const Text('统一弹窗标题'),
                        content: const Text('弹窗内容与操作按钮统一玻璃背景'),
                        actions: [
                          GlassButton.ghost(
                            onPressed: () {},
                            label: const Text('关闭'),
                          ),
                          GlassButton.primary(
                            onPressed: () {},
                            label: const Text('确定'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('测试开关'));
        await tester.tap(find.text('双行'));
        await tester.tap(find.text('记住选择'));
        await tester.tap(find.text('主要操作'));
        await tester.tap(find.text('次要操作'));
        await tester.tap(find.text('删除'));
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        expect(switchValue, isTrue);
        expect(segment, 2);
        expect(checked, isTrue);
        expect(primaryClicks, 1);
        expect(secondaryClicks, 1);
        expect(destructiveClicks, 1);
        expect(ghostClicks, 1);
        expect(find.byType(GlassAlertDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  Future<void> checkWideSettings(WidgetTester tester, DeviceType device) async {
    final music = MusicController(player: _FakePlayer());
    final theme = AppThemeController();
    final navigation = DesktopNavigation();
    addTearDown(() {
      music.dispose();
      theme.dispose();
      navigation.dispose();
    });

    await Portal.acceptLogin({
      'id': 1,
      'email': 'test@example.com',
      'nickname': '测试用户',
      'token': 'tok',
    });

    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicControllerOverrideProvider.overrideWithValue(music),
          deviceInfoProvider.overrideWithValue(
            AppDeviceInfo(
              type: device,
              operatingSystem: 'macos',
              operatingSystemVersion: '',
              isSimulator: true,
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(AppThemeColor.springGreen, Brightness.light),
          navigatorObservers: [navigation],
          home: DesktopNavigationScope(
            navigation: navigation,
            child: MusicHome(themeController: theme),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 检查「歌单」页
    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.text('本地歌曲'), findsOneWidget);

    // 检查「我的」页
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('听歌排行'), findsOneWidget);
    expect(find.text('下载管理'), findsOneWidget);

    // 进入桌面分栏设置页
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings_sidebar_indicator')),
      findsOneWidget,
    );
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.byType(RaisedGlass), findsWidgets);
    expect(find.text('外观与显示'), findsOneWidget);
    expect(find.text('数据管理'), findsNothing);
    expect(find.text('音乐缓存管理'), findsOneWidget);

    // 切换设置分栏
    await tester.tap(find.text('播放管理'));
    await tester.pumpAndSettle();
    expect(find.text('播放页样式'), findsOneWidget);

    await tester.tap(find.text('磨砂质感'));
    await tester.pumpAndSettle();
    expect(find.text('启用毛玻璃'), findsOneWidget);
    await tester.tap(find.text('播放管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('磨砂质感'));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.text('启用毛玻璃'))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('设置子页面')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('设置子页面'), findsOneWidget);
    navigation.back();
    await tester.pumpAndSettle();
    expect(find.text('启用毛玻璃'), findsOneWidget);
    navigation.back();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings_sidebar_indicator')),
      findsNothing,
    );
    expect(navigation.canGoForward, isTrue);
    navigation.forward();
    await tester.pumpAndSettle();
    expect(find.text('外观与显示'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Portal.resetForTest();
  }

  for (final device in [DeviceType.pc, DeviceType.pad]) {
    testWidgets(
      '$device 歌单、我的与分栏设置页及返回导航',
      (tester) => checkWideSettings(tester, device),
    );
  }

  testWidgets('手机设置页按 Apple 分组呈现并保留逐页跳转', (tester) async {
    final music = MusicController(player: _FakePlayer());
    final theme = AppThemeController();
    addTearDown(() {
      music.dispose();
      theme.dispose();
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicControllerOverrideProvider.overrideWithValue(music),
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.mobile,
              operatingSystem: 'ios',
              operatingSystemVersion: '',
              isSimulator: true,
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(AppThemeColor.springGreen, Brightness.dark),
          home: MusicHome(themeController: theme),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.byType(CircleAvatar), findsNothing);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('外观与显示'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    await tester.ensureVisible(find.text('音乐缓存管理'));
    await tester.pumpAndSettle();
    expect(find.text('音乐缓存管理'), findsOneWidget);
    expect(find.text('数据管理'), findsNothing);
    await tester.ensureVisible(find.text('播放管理'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('播放管理'));
    await tester.pumpAndSettle();
    expect(find.text('播放页样式'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RaisedGlass 在深浅主题、玻璃开关及自定义参数下正常渲染', (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final enabled in [true, false]) {
        GlassSettings.current.value = GlassSettings(enabled: enabled);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(AppThemeColor.springGreen, brightness),
            home: Scaffold(
              body: Column(
                children: [
                  RaisedGlass.icon(
                    const Icon(SolarIconsBold.settings, size: 15),
                    size: 28,
                    radius: 8,
                    accent: const Color(0xff4a88c7),
                  ),
                  const RaisedGlass(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    radius: 14,
                    elevation: 1.2,
                    child: Text('凸出玻璃标签'),
                  ),
                  const SettingsIconBadge(
                    icon: SolarIconsBold.layers,
                    color: Color(0xff4ba0b8),
                    size: 28,
                    iconSize: 15,
                    radius: 8,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(RaisedGlass), findsNWidgets(3));
        expect(find.text('凸出玻璃标签'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }

    // 动态调整光照参数应触发重绘且不报错
    GlassSettings.current.value = const GlassSettings(
      enabled: true,
      values: {GlassParameter.light: 85},
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机端 BubbleDropdown 弹出滚轮选择器，支持取消与确认，并支持底部操作表与主题面板', (
    tester,
  ) async {
    var selected = 'a';
    var previewed = 'a';
    var cancelled = false;
    String? sheetResult;
    final themeController = AppThemeController();
    addTearDown(themeController.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.mobile,
              operatingSystem: 'ios',
              operatingSystemVersion: '',
              isSimulator: true,
            ),
          ),
        ],
        child: ListenableBuilder(
          listenable: themeController,
          builder: (context, _) => MaterialApp(
            theme: buildAppTheme(themeController.color, Brightness.light),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BubbleDropdown<String>(
                        pickerTitle: '选择项',
                        value: selected,
                        onPreview: (v) => previewed = v,
                        onCancel: () => cancelled = true,
                        onChanged: (v) => setState(() => selected = v),
                        items: const [
                          DropdownMenuItem(value: 'a', child: Text('选项甲')),
                          DropdownMenuItem(value: 'b', child: Text('选项乙')),
                        ],
                      ),
                      GlassButton.secondary(
                        onPressed: () async {
                          sheetResult = await showMobileActionSheet<String>(
                            context: context,
                            title: '歌单操作',
                            actions: const [
                              MobileActionSheetItem(
                                value: 'delete',
                                label: '删除项目',
                                destructive: true,
                              ),
                            ],
                          );
                        },
                        label: const Text('打开操作表'),
                      ),
                      GlassButton.primary(
                        onPressed: () => showMobileThemeSheet(
                          context: context,
                          themeController: themeController,
                        ),
                        label: const Text('打开主题面板'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // 1. 滚轮选择器：打开、点击另一项实时预览、点击取消回滚
    await tester.tap(find.text('选项甲'));
    await tester.pumpAndSettle();
    expect(find.text('选择项'), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);
    await tester.tap(find.text('选项乙'));
    await tester.pumpAndSettle();
    expect(previewed, 'b');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(cancelled, isTrue);
    expect(selected, 'a');

    // 2. 滚轮选择器：再次打开并确认
    await tester.tap(find.text('选项甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选项乙'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(selected, 'b');

    // 3. 手机底部操作表
    await tester.tap(find.text('打开操作表'));
    await tester.pumpAndSettle();
    expect(find.text('歌单操作'), findsOneWidget);
    await tester.tap(find.text('删除项目'));
    await tester.pumpAndSettle();
    expect(sheetResult, 'delete');

    // 4. 手机主题面板切换主题色
    await tester.tap(find.text('打开主题面板'));
    await tester.pumpAndSettle();
    expect(find.text('外观与主题色'), findsOneWidget);
    await tester.tap(find.text('胭脂红'));
    await tester.pumpAndSettle();
    expect(themeController.color, AppThemeColor.rouge);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机底部导航栏保持 60dp 胶囊比例，图标与文字在滑块内垂直居中且支持大字号与深浅主题', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final enabled in [true, false]) {
        GlassSettings.current.value = GlassSettings(enabled: enabled);
        final music = MusicController(player: _FakePlayer());
        final theme = AppThemeController();
        var currentTab = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              musicControllerOverrideProvider.overrideWithValue(music),
              deviceInfoProvider.overrideWithValue(
                const AppDeviceInfo(
                  type: DeviceType.mobile,
                  operatingSystem: 'ios',
                  operatingSystemVersion: '',
                  isSimulator: true,
                ),
              ),
            ],
            child: MaterialApp(
              theme: buildAppTheme(AppThemeColor.springGreen, brightness),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: enabled
                      ? TextScaler.noScaling
                      : const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: StatefulBuilder(
                builder: (context, setState) => NavbarLayout(
                  tab: currentTab,
                  selectTab: (i) => setState(() => currentTab = i),
                  themeController: theme,
                  onSettings: () {},
                  onProfile: () {},
                  extendBody: true,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final indicatorFinder = find.byKey(
          const ValueKey('mobile_glass_indicator'),
        );
        expect(indicatorFinder, findsOneWidget);

        final indicatorRect = tester.getRect(indicatorFinder);
        expect(indicatorRect.height, closeTo(52, 0.5));

        final discoverRect = tester.getRect(find.text('发现'));
        expect(discoverRect.top, greaterThan(indicatorRect.top + 4));
        expect(discoverRect.bottom, lessThan(indicatorRect.bottom - 4));
        expect(
          discoverRect.center.dx,
          closeTo(indicatorRect.center.dx, 1.0),
        );

        await tester.tap(find.text('歌单'));
        await tester.pumpAndSettle();
        expect(currentTab, 1);
        final playlistIndicator = tester.getRect(indicatorFinder);
        final playlistRect = tester.getRect(find.text('歌单'));
        expect(
          playlistRect.center.dx,
          closeTo(playlistIndicator.center.dx, 1.0),
        );

        await tester.tap(find.text('我的'));
        await tester.pumpAndSettle();
        expect(currentTab, 2);
        final profileIndicator = tester.getRect(indicatorFinder);
        final profileRect = tester.getRect(find.text('我的'));
        expect(
          profileRect.center.dx,
          closeTo(profileIndicator.center.dx, 1.0),
        );
        expect(profileRect.bottom, lessThan(profileIndicator.bottom - 4));
        expect(tester.takeException(), isNull);

        music.dispose();
        theme.dispose();
      }
    }
  });
}
