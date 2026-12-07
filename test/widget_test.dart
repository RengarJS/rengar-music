import 'package:rengar_music/core/app_errors.dart';

import 'dart:ui' as ui;
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:amlv/amlv.dart' show LyricLine;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/audio_cache.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/desktop_lyrics.dart';
import 'package:rengar_music/core/ceru_manifest.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/music_provider.dart';
import 'package:rengar_music/core/music_storage.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/home.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/music_page_scaffold.dart';
import 'package:rengar_music/features/platform_widgets.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/search_page.dart';
import 'package:rengar_music/features/song_download.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SearchTestController extends MusicController {
  final searches = <(String, String?)>[];

  @override
  Future<void> initialize() async {
    sources = [
      const MusicSource(
        id: 'test',
        name: '测试音源',
        version: '',
        author: '',
        pluginId: 'test',
      ),
    ];
    searchProviders = [
      const CeruProvider(id: 'tx', name: 'QQ音乐', protocols: ['music.search@1']),
      const CeruProvider(
        id: 'wy',
        name: '网易云音乐',
        protocols: ['music.search@1'],
      ),
    ];
    selectedProvider = 'tx';
    notifyListeners();
  }

  @override
  Future<void> search(String keyword) async {
    searches.add((keyword, selectedProvider));
    hasSearched = true;
    notifyListeners();
  }
}

class TestAudioCache extends AudioCache {
  int clearCalls = 0;

  @override
  Future<void> clear() async {
    clearCalls++;
  }
}

class CacheTestController extends SearchTestController {
  final TestAudioCache cache = TestAudioCache();

  @override
  TestAudioCache get audioCache => cache;
}

class SongQualityUiController extends SearchTestController {
  String quality = '320k';
  List<String> options = ['128k', '320k', 'flac'];
  @override
  List<String> get currentSongQualities => options;
  @override
  String? get currentSongQuality => quality;
  @override
  Future<void> selectSongQuality(String value) async {
    quality = value;
    notifyListeners();
  }
}

class QualityNotificationTestController extends SearchTestController {
  final changes =
      StreamController<
        ({String unavailable, String selected, String source})
      >.broadcast();

  @override
  Stream<({String unavailable, String selected, String source})>
  get qualitySwitches => changes.stream;

  @override
  void dispose() {
    changes.close();
    super.dispose();
  }
}

class DownloadFeedbackManager extends DownloadManager {
  DownloadFeedbackManager()
    : super(
        storage: MusicStorage(),
        resolve: (_, _) async => throw StateError('unused'),
      );

  String? selectedQuality;
  Song? selectedSong;
  bool added = true;
  bool fail = false;
  Completer<void>? pendingLoad;
  final existing = <DownloadTask>[];
  DownloadTask? removed;
  DownloadTask? retried;
  final covers = <String, File>{};

  void refresh() => notifyListeners();

  @override
  Future<File?> coverFor(DownloadTask task) async => covers[task.id];

  @override
  Future<void> load() => pendingLoad?.future ?? Future.value();

  @override
  Future<void> verifyFiles() async {}

  @override
  Future<void> remove(DownloadTask task) async {
    removed = task;
    existing.remove(task);
    notifyListeners();
  }

  @override
  Future<void> retry(DownloadTask task) async {
    retried = task;
  }

  @override
  List<DownloadTask> get tasks => List.unmodifiable(existing);

  @override
  DownloadTask? taskFor(Song song, String? quality) => existing
      .where(
        (task) =>
            task.song.id == song.id &&
            task.song.source == song.source &&
            task.quality == quality,
      )
      .firstOrNull;

  @override
  Future<bool> enqueue(Song song, String? quality) async {
    selectedSong = song;
    selectedQuality = quality;
    if (fail) throw StateError('failed');
    return added;
  }
}

class DownloadFeedbackController extends SongQualityUiController {
  final _downloadFeedback = DownloadFeedbackManager();
  DownloadTask? played;
  Completer<bool>? pendingPlayback;
  bool showCurrentOnPlay = false;

  @override
  DownloadFeedbackManager get downloads => _downloadFeedback;

  @override
  Future<bool> playDownload(DownloadTask task) async {
    played = task;
    final success = await (pendingPlayback?.future ?? Future.value(true));
    if (success && showCurrentOnPlay) {
      current = task.song;
      notifyListeners();
    }
    return success;
  }
}

class MultipleSourcesTestController extends SearchTestController {
  int updateCalls = 0;
  Completer<SourceUpdateResult>? pendingUpdate;
  @override
  Future<SourceUpdateResult> updateSource(
    MusicSource source, {
    required Future<bool> Function(CeruManifest manifest) confirm,
  }) async {
    updateCalls++;
    return pendingUpdate == null
        ? SourceUpdateResult.cancelled
        : await pendingUpdate!.future;
  }

  @override
  Future<void> initialize() async {
    sources = [
      const MusicSource(
        id: 'first',
        name: '音源一',
        version: '1.0',
        author: '作者一',
        pluginId: 'first',
        qualities: ['128k', 'flac'],
        platforms: [
          CeruProvider(
            id: 'tx',
            name: 'QQ音乐',
            protocols: ['music.resolve@1'],
            qualities: ['128k', 'flac'],
          ),
          CeruProvider(
            id: 'wy',
            name: '网易云音乐',
            protocols: ['music.resolve@1'],
            qualities: ['128k', '320k', 'hires'],
          ),
        ],
      ),
      const MusicSource(
        id: 'second',
        name: '音源二',
        version: '',
        author: '',
        pluginId: 'second',
        qualities: ['320k', 'flac'],
        platforms: [
          CeruProvider(
            id: 'kg',
            name: '酷狗音乐',
            protocols: ['music.resolve@1'],
            qualities: ['320k', 'flac'],
          ),
        ],
      ),
    ];
    notifyListeners();
  }

  @override
  Future<void> removeSource(MusicSource source) async {
    sources = sources.where((item) => item.id != source.id).toList();
    notifyListeners();
  }
}

class ImportTestController extends SearchTestController {
  int imported = 0;

  @override
  Future<void> initialize() async {}

  bool simulateOlder = false;

  @override
  Future<SourceImportResult> importSource({
    required Future<bool> Function(
      MusicSource existing,
      CeruManifest incoming,
      bool isLower,
    )
    confirmReplacement,
  }) async {
    if (simulateOlder) {
      final accepted = await confirmReplacement(
        const MusicSource(
          id: 'existing',
          name: '测试音源',
          version: '2.0',
          author: '',
          pluginId: 'test',
        ),
        const CeruManifest(
          id: 'test',
          name: '测试音源',
          version: '1.0',
          author: '',
          providers: [],
          actions: [],
        ),
        true,
      );
      if (accepted) imported++;
      return accepted
          ? SourceImportResult.replaced
          : SourceImportResult.cancelled;
    }
    imported++;
    return SourceImportResult.imported;
  }
}

const _mobileDevice = AppDeviceInfo(
  type: DeviceType.mobile,
  operatingSystem: 'ios',
  operatingSystemVersion: 'test',
);

void main() {
  setUp(() => playerSheetVisible.value = false);

  testWidgets('桌面歌词设置在独立页面打开并可返回设置', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = SearchTestController();
    const channel = MethodChannel('test/desktop_lyrics_navigation');
    final lyrics = DesktopLyrics(controller, channel: channel)..start();
    final themeController = AppThemeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicControllerOverrideProvider.overrideWithValue(controller),
          deviceInfoProvider.overrideWithValue(
            const AppDeviceInfo(
              type: DeviceType.pc,
              operatingSystem: 'test',
              operatingSystemVersion: 'test',
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) =>
              DesktopLyricsScope(controller: lyrics, child: child!),
          home: MusicHome(themeController: themeController),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('theme_mode_dropdown')), findsOneWidget);
    expect(find.text('显示行数'), findsNothing);
    await tester.tap(find.text('桌面歌词设置'));
    await tester.pumpAndSettle();
    Future<void> requestSettings() async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('openSettings'),
            ),
            (_) {},
          );
      await tester.pumpAndSettle();
    }

    await requestSettings();
    expect(find.text('显示行数'), findsOneWidget);
    expect(find.text('主题色'), findsNothing);
    await tester.ensureVisible(find.text('背景不透明度'));
    await tester.pumpAndSettle();
    expect(find.text('背景不透明度'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('桌面歌词设置'), findsOneWidget);
    expect(find.text('显示行数'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await requestSettings();
    expect(find.text('显示行数'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('显示行数'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    themeController.dispose();
    lyrics.dispose();
    controller.dispose();
  });

  testWidgets('下载快捷入口使用设备宽屏布局并限制内容宽度', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = DownloadFeedbackController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    for (final type in [DeviceType.pad, DeviceType.pc, DeviceType.mobile]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceInfoProvider.overrideWithValue(
              AppDeviceInfo(
                type: type,
                operatingSystem: 'test',
                operatingSystemVersion: 'test',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => openDownloadManagement(context, controller),
                  child: const Text('打开下载'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开下载'));
      await tester.pumpAndSettle();
      final page = tester.widget<MusicPageScaffold>(
        find.byType(MusicPageScaffold),
      );
      expect(page.wideLayout, type != DeviceType.mobile);
      expect(tester.getSize(find.byType(DownloadsView)).width, 1800);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    controller.dispose();
  });

  testWidgets('平板和电脑隐藏返回提示并保留无障碍标签，手机保留提示', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });

    for (final type in [DeviceType.pad, DeviceType.pc, DeviceType.mobile]) {
      final controller = SearchTestController();
      await tester.pumpWidget(
        RengarApp(
          controller: controller,
          deviceInfo: AppDeviceInfo(
            type: type,
            operatingSystem: 'test',
            operatingSystemVersion: 'test',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (type == DeviceType.mobile) {
        await tester.tap(find.text('我的'));
        await tester.pumpAndSettle();
      }
      await tester.tap(
        type == DeviceType.mobile
            ? find.byTooltip('设置')
            : find.byIcon(Icons.settings_outlined).last,
      );
      await tester.pumpAndSettle();

      final back = find.byType(BackButton);
      final tooltip = find.descendant(of: back, matching: find.byType(Tooltip));
      expect(tooltip, findsOneWidget);
      expect(
        tester.state<TooltipState>(tooltip).ensureTooltipVisible(),
        type == DeviceType.mobile,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Back', findRichText: true),
        type == DeviceType.mobile ? findsOneWidget : findsNothing,
      );
      if (type != DeviceType.mobile) {
        expect(
          tester.getSemantics(
            find.byKey(const ValueKey('desktop_back_button')),
          ),
          matchesSemantics(label: 'Back', isButton: true, hasTapAction: true),
        );
      }
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing);
      if (type != DeviceType.mobile) {
        await tester.tap(
          find.descendant(
            of: find.byType(MusicSidebarNavigation),
            matching: find.text('我的'),
          ),
        );
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('最近播放'));
      await tester.pumpAndSettle();
      final sliverBackTooltip = find.descendant(
        of: find.byType(BackButton),
        matching: find.byType(Tooltip),
      );
      expect(
        tester.state<TooltipState>(sliverBackTooltip).ensureTooltipVisible(),
        type == DeviceType.mobile,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }
    semantics.dispose();
  });

  testWidgets('平板和电脑使用左侧导航，手机保留底部导航', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });

    for (final type in [DeviceType.pad, DeviceType.pc, DeviceType.mobile]) {
      final controller = SearchTestController()
        ..resolvingSong = const Song(
          id: 'navigation-test',
          title: '正在播放',
          artist: '测试歌手',
          source: 'test',
        );
      await tester.pumpWidget(
        RengarApp(
          controller: controller,
          deviceInfo: AppDeviceInfo(
            type: type,
            operatingSystem: 'test',
            operatingSystemVersion: 'test',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final isSide = type != DeviceType.mobile;
      expect(
        find.byType(MusicSidebarNavigation),
        isSide ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(NavigationBar),
        isSide ? findsNothing : findsOneWidget,
      );
      expect(find.byType(MusicMiniPlayer), findsOneWidget);
      if (isSide) {
        final rail = find.byType(MusicSidebarNavigation);
        final brand = find.descendant(
          of: rail,
          matching: find.text('Rengar\nMusic'),
        );
        expect(brand, findsOneWidget);
        expect(
          find.descendant(
            of: rail,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is AssetImage &&
                  (widget.image as AssetImage).assetName ==
                      'assets/app_icon.png',
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester.getRect(brand).bottom,
          lessThan(
            tester
                .getRect(find.descendant(of: rail, matching: find.text('发现')))
                .top,
          ),
        );
        expect(
          tester.getRect(rail).right,
          lessThanOrEqualTo(tester.getRect(find.byType(MusicMiniPlayer)).left),
        );
      }
      final navigation = find.byType(
        isSide ? MusicSidebarNavigation : NavigationBar,
      );
      for (final (index, label) in [(1, '歌单'), (2, '我的'), (0, '发现')]) {
        await tester.tap(
          find.descendant(of: navigation, matching: find.text(label)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final selected = isSide
            ? tester.widget<MusicSidebarNavigation>(navigation).selectedIndex
            : tester.widget<NavigationBar>(navigation).selectedIndex;
        expect(selected, index);
        expect(find.byType(MusicMiniPlayer), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }
  });

  testWidgets('平板和电脑侧栏随窗口宽度滑动收起和展开', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    const device = AppDeviceInfo(
      type: DeviceType.pc,
      operatingSystem: 'test',
      operatingSystemVersion: 'test',
    );
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: device),
    );
    await tester.pumpAndSettle();
    final rail = find.byType(MusicSidebarNavigation);
    expect(tester.widget<MusicSidebarNavigation>(rail).extended, isTrue);
    expect(find.text('Rengar\nMusic'), findsOneWidget);
    expect(tester.getRect(rail).left, 12);
    expect(tester.getSize(rail).width, 144);
    expect(
      tester.getRect(find.byType(MusicSearchBar)).left -
          tester.getRect(rail).right,
      12,
    );
    expect(tester.widget<MusicSidebarNavigation>(rail).iconSize, 24);

    tester.view.physicalSize = const Size(700, 768);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(rail).width, inExclusiveRange(56, 144));
    await tester.pumpAndSettle();
    expect(tester.widget<MusicSidebarNavigation>(rail).extended, isFalse);
    expect(tester.getSize(rail).width, 56);
    expect(find.text('Rengar\nMusic'), findsNothing);
    expect(tester.widget<MusicSidebarNavigation>(rail).iconSize, 20);
    expect(
      tester.getRect(find.byType(MusicSearchBar)).left -
          tester.getRect(rail).right,
      12,
    );
    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();
    expect(tester.widget<MusicSidebarNavigation>(rail).selectedIndex, 1);

    tester.view.physicalSize = const Size(1024, 768);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(rail).width, inExclusiveRange(56, 144));
    await tester.pumpAndSettle();
    expect(tester.widget<MusicSidebarNavigation>(rail).extended, isTrue);
    expect(tester.getSize(rail).width, 144);
    expect(find.text('Rengar\nMusic'), findsOneWidget);
    expect(tester.widget<MusicSidebarNavigation>(rail).selectedIndex, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('展开侧栏的选中背景覆盖文字并随导航切换', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    const device = AppDeviceInfo(
      type: DeviceType.pc,
      operatingSystem: 'test',
      operatingSystemVersion: 'test',
    );
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: RengarApp(controller: controller, deviceInfo: device),
      ),
    );
    await tester.pumpAndSettle();
    final rail = find.byType(MusicSidebarNavigation);
    Finder label(String text) =>
        find.descendant(of: rail, matching: find.text(text));

    Future<int> backgroundPixel(String text) async {
      final rect = tester.getRect(label(text));
      final value = await tester.runAsync(() async {
        final image =
            await (boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final x = rect.center.dx.floor();
        final y = (rect.center.dy - 13).floor();
        final offset = (y * image.width + x) * 4;
        final pixels = data!.buffer.asUint8List();
        final pixel =
            (pixels[offset] << 24) |
            (pixels[offset + 1] << 16) |
            (pixels[offset + 2] << 8) |
            pixels[offset + 3];
        image.dispose();
        return pixel;
      });
      return value!;
    }

    final selected = await backgroundPixel('发现');
    final unselected = await backgroundPixel('歌单');
    expect(selected, isNot(unselected));
    await tester.tap(label('歌单'));
    await tester.pumpAndSettle();
    expect(await backgroundPixel('发现'), unselected);
    expect(await backgroundPixel('歌单'), selected);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('侧栏底部快捷入口切换外观并打开搜索和设置', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    const device = AppDeviceInfo(
      type: DeviceType.pc,
      operatingSystem: 'test',
      operatingSystemVersion: 'test',
    );
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: device),
    );
    await tester.pumpAndSettle();

    final rail = find.byType(MusicSidebarNavigation);
    double iconCenterX(IconData icon) => tester
        .getCenter(find.descendant(of: rail, matching: find.byIcon(icon)))
        .dx;

    expect(
      iconCenterX(Icons.brightness_auto_outlined),
      iconCenterX(Icons.explore_rounded),
    );
    expect(
      iconCenterX(Icons.search_rounded),
      iconCenterX(Icons.explore_rounded),
    );
    expect(
      iconCenterX(Icons.settings_outlined),
      iconCenterX(Icons.explore_rounded),
    );
    expect(
      tester.getBottomLeft(rail).dy -
          tester
              .getCenter(
                find.descendant(
                  of: rail,
                  matching: find.byIcon(Icons.settings_outlined),
                ),
              )
              .dy,
      closeTo(32, 1),
    );

    Finder action(IconData icon) =>
        find.descendant(of: rail, matching: find.byIcon(icon));

    for (final label in ['跟随系统', '浅色模式', '深色模式', '搜索', '设置']) {
      expect(
        find.descendant(of: rail, matching: find.text(label)),
        findsNothing,
      );
    }
    expect(find.byTooltip('跟随系统'), findsOneWidget);
    expect(action(Icons.light_mode_outlined), findsNothing);
    expect(action(Icons.dark_mode_outlined), findsNothing);

    for (final width in [1024.0, 700.0]) {
      tester.view.physicalSize = Size(width, 768);
      await tester.pumpAndSettle();
      for (final entry in [
        (icon: Icons.brightness_auto_outlined, label: '跟随系统'),
        (icon: Icons.search_rounded, label: '搜索'),
        (icon: Icons.settings_outlined, label: '设置'),
      ]) {
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        final icon = action(entry.icon);
        await mouse.addPointer(location: tester.getCenter(icon));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        final label = find.text(entry.label);
        expect(label, findsOneWidget);
        expect(
          tester.getTopLeft(label).dx,
          greaterThan(tester.getTopRight(icon).dx),
        );
        expect(
          tester.getCenter(label).dy,
          closeTo(tester.getCenter(icon).dy, 1),
        );
        await mouse.removePointer();
        await tester.pumpAndSettle();
      }
    }
    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();

    await tester.tap(action(Icons.search_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(MusicSearchPage), findsOneWidget);
    expect(rail, findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(MusicSearchPage)).dx,
      greaterThanOrEqualTo(tester.getTopRight(rail).dx),
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(MusicSearchPage), findsNothing);

    await tester.tap(action(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: rail, matching: find.text('歌单')));
    await tester.pumpAndSettle();
    expect(find.byType(MusicSearchPage), findsNothing);

    await tester.tap(action(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('theme_mode_dropdown')), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    for (final option in [
      (
        previousIcon: Icons.brightness_auto_outlined,
        mode: ThemeMode.light,
        label: '浅色模式',
        icon: Icons.light_mode_outlined,
      ),
      (
        previousIcon: Icons.light_mode_outlined,
        mode: ThemeMode.dark,
        label: '深色模式',
        icon: Icons.dark_mode_outlined,
      ),
      (
        previousIcon: Icons.dark_mode_outlined,
        mode: ThemeMode.system,
        label: '跟随系统',
        icon: Icons.brightness_auto_outlined,
      ),
    ]) {
      await tester.tap(action(option.previousIcon));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<ThemeMode>), findsNothing);
      expect(action(option.previousIcon), findsNothing);
      expect(action(option.icon), findsOneWidget);
      expect(find.byTooltip(option.label), findsOneWidget);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        option.mode,
      );
      expect(
        (await SharedPreferences.getInstance()).getString('theme_mode'),
        option.mode.name,
      );
    }

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(rail)).brightness, Brightness.dark);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(rail)).brightness, Brightness.light);

    await tester.tap(action(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButton<ThemeMode>>(
            find.byKey(const ValueKey('theme_mode_dropdown')),
          )
          .value,
      ThemeMode.system,
    );
    await tester.tap(find.byKey(const ValueKey('theme_mode_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色模式').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(action(Icons.dark_mode_outlined), findsOneWidget);
    await tester.tap(action(Icons.dark_mode_outlined));
    await tester.pumpAndSettle();
    expect(action(Icons.brightness_auto_outlined), findsOneWidget);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('自动切换音质时显示全局提示并自动消失', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = QualityNotificationTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    controller.changes.add((
      unavailable: 'flac',
      selected: '320k',
      source: 'test',
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('无损音质不可用，已自动切换成超高'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('无损音质不可用，已自动切换成超高'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('导入新音源直接完成，导入旧版本前询问是否替换', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = ImportTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('音源与音质'));
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入本地音源'));
    await tester.pumpAndSettle();
    expect(controller.imported, 1);
    expect(find.byType(AlertDialog), findsNothing);
    controller.simulateOlder = true;
    await tester.tap(find.text('导入本地音源'));
    await tester.pumpAndSettle();
    expect(find.text('导入较旧版本？'), findsOneWidget);
    expect(find.textContaining('当前版本：2.0'), findsOneWidget);
    expect(find.textContaining('导入版本：1.0'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.imported, 1);
    await tester.tap(find.text('导入本地音源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();
    expect(controller.imported, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('音源与音质可以选择当前音源', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = MultipleSourcesTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('音源与音质'));
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(find.text('作者一'), findsOneWidget);
    expect(find.text('1.0'), findsOneWidget);
    expect(find.text('平台默认音质'), findsOneWidget);
    expect(find.text('QQ音乐'), findsOneWidget);
    expect(find.text('网易云音乐'), findsOneWidget);
    expect(
      controller.qualityForPlatform(
        controller.sources.first,
        controller.sources.first.platforms.first,
      ),
      'flac',
    );
    expect(
      controller.qualityForPlatform(
        controller.sources.first,
        controller.sources.first.platforms.last,
      ),
      '320k',
    );
    await tester.tap(find.byTooltip('选择QQ音乐音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标准品质').last);
    await tester.pumpAndSettle();
    expect(
      controller.qualityForPlatform(
        controller.sources.first,
        controller.sources.first.platforms.first,
      ),
      '128k',
    );
    expect(
      controller.qualityForPlatform(
        controller.sources.first,
        controller.sources.first.platforms.last,
      ),
      '320k',
    );
    expect(controller.selectedSource?.id, 'first');
    expect(find.text('当前'), findsOneWidget);
    expect(find.text('选取'), findsNothing);
    expect(find.byTooltip('删除音源'), findsNothing);
    await tester.tap(find.text('音源二'));
    await tester.pumpAndSettle();
    expect(controller.selectedSource?.id, 'second');
    expect(find.text('酷狗音乐'), findsOneWidget);
    expect(find.text('QQ音乐'), findsNothing);
    expect(find.text('当前'), findsOneWidget);
    final currentCard = find.ancestor(
      of: find.text('音源二'),
      matching: find.byType(Card),
    );
    expect(
      find.descendant(of: currentCard, matching: find.text('当前')),
      findsOneWidget,
    );
    final feedback = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') feedback.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.longPress(find.text('音源一'));
    await tester.pumpAndSettle();
    expect(feedback.single.arguments, 'HapticFeedbackType.mediumImpact');
    expect(find.text('更新音源'), findsOneWidget);
    expect(find.byIcon(Icons.system_update_alt_rounded), findsOneWidget);
    expect(find.text('删除音源'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    expect(controller.updateCalls, 1); // 启动时检查当前音源。
    await tester.tap(find.text('更新音源'));
    await tester.pumpAndSettle();
    expect(controller.updateCalls, 2);
    await tester.longPress(find.text('音源一'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除音源'));
    await tester.pumpAndSettle();
    expect(find.text('删除音源？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('音源一'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('音源更新进度和结果在当前页及切换页面后均可见', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = MultipleSourcesTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('音源与音质'));
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();

    controller.pendingUpdate = Completer<SourceUpdateResult>();
    await tester.longPress(find.text('音源一'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新音源'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在检查音源更新…'), findsOneWidget);
    controller.pendingUpdate!.complete(SourceUpdateResult.upToDate);
    await tester.pump();
    expect(find.text('正在检查音源更新…'), findsNothing);
    expect(find.text('未发现可用更新'), findsOneWidget);

    controller.pendingUpdate = Completer<SourceUpdateResult>();
    await tester.longPress(find.text('音源一'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新音源'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在检查音源更新…'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('正在检查音源更新…'), findsOneWidget);
    controller.pendingUpdate!.completeError(const FormatException('更新检查失败'));
    await tester.pump();
    expect(find.text('更新检查失败'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('窄屏长音源标题限制两行，作者和操作位于同一行', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = MultipleSourcesTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    const longName = '这是一个很长很长很长很长很长很长很长很长很长的音源名称';
    controller.sources = [
      const MusicSource(
        id: 'first',
        name: longName,
        version: '1.2.3',
        author: '作者',
        pluginId: 'first',
        qualities: ['flac24bit', 'flac'],
        platforms: [
          CeruProvider(
            id: 'test',
            name: '测试平台',
            protocols: ['music.resolve@1'],
            qualities: ['flac24bit', 'flac'],
          ),
        ],
      ),
    ];
    controller.notifyListeners();
    await tester.pump();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('音源与音质'));
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(longName)).maxLines, 2);
    final titleRect = tester.getRect(find.text(longName));
    final versionRect = tester.getRect(find.text('1.2.3'));
    expect(versionRect.left, greaterThanOrEqualTo(titleRect.right));
    expect(versionRect.top, lessThan(tester.getTopLeft(find.text('作者')).dy));
    final authorCenter = tester.getCenter(find.text('作者'));
    final sourceCenter = tester.getCenter(find.text('当前'));
    expect((sourceCenter.dy - authorCenter.dy).abs(), lessThan(2));
    expect(find.byTooltip('选择测试平台音质'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('清空缓存整行可点击，确认后才执行', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = CacheTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空音乐缓存'));
    await tester.pumpAndSettle();
    expect(find.text('清空音乐缓存？'), findsOneWidget);
    expect(controller.audioCache.clearCalls, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(controller.audioCache.clearCalls, 0);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(controller.audioCache.clearCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('外观默认跟随系统，手动选择后保存并可恢复跟随系统', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final controller = SearchTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<DropdownButton<ThemeMode>>(
            find.byKey(const ValueKey('theme_mode_dropdown')),
          )
          .value,
      ThemeMode.system,
    );
    Brightness brightness() =>
        Theme.of(tester.element(find.text('外观'))).brightness;
    expect(brightness(), Brightness.light);
    await tester.tap(find.byKey(const ValueKey('theme_mode_dropdown')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.brightness_auto_outlined), findsWidgets);
    expect(find.byIcon(Icons.light_mode_outlined), findsWidgets);
    expect(find.byIcon(Icons.dark_mode_outlined), findsWidgets);
    await tester.tap(find.text('深色模式').last);
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
    expect(
      (await SharedPreferences.getInstance()).getString(
        AppThemeController.modePreferenceKey,
      ),
      'dark',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
    await tester.tap(find.byKey(const ValueKey('theme_mode_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色模式').last);
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    await tester.tap(find.byKey(const ValueKey('theme_mode_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('跟随系统').last);
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
    expect(
      (await SharedPreferences.getInstance()).getString(
        AppThemeController.modePreferenceKey,
      ),
      'system',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('主题色立即应用并在重新启动后保留，深色模式也跟随', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    expect(find.text('主题色'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('theme_color_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('海洋蓝').last);
    await tester.pumpAndSettle();
    ColorScheme scheme() =>
        Theme.of(tester.element(find.text('主题色'))).colorScheme;
    expect(
      scheme().primary,
      ColorScheme.fromSeed(seedColor: AppThemeColor.ocean.seed).primary,
    );
    expect(
      tester
          .widget<DropdownButton<AppThemeColor>>(
            find.byKey(const ValueKey('theme_color_dropdown')),
          )
          .value,
      AppThemeColor.ocean,
    );
    expect(
      (await SharedPreferences.getInstance()).getString(
        AppThemeController.preferenceKey,
      ),
      'ocean',
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(
      scheme().primary,
      ColorScheme.fromSeed(
        seedColor: AppThemeColor.ocean.seed,
        brightness: Brightness.dark,
      ).primary,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(
      app.theme!.colorScheme.primary,
      ColorScheme.fromSeed(seedColor: AppThemeColor.ocean.seed).primary,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('页面框架随播放状态显示卡片，并支持隐藏', (tester) async {
    final controller = SearchTestController();
    Widget page({bool showPlayer = true}) => MaterialApp(
      home: MusicPageScaffold(
        music: controller,
        showPlayer: showPlayer,
        body: const Text('页面内容'),
      ),
    );

    await tester.pumpWidget(page());
    expect(find.byType(MusicMiniPlayer), findsNothing);

    controller.current = const Song(
      id: '1',
      title: '共享播放',
      artist: '歌手',
      source: 'test',
    );
    controller.notifyListeners();
    await tester.pump();
    expect(find.text('共享播放'), findsOneWidget);

    await tester.pumpWidget(page(showPlayer: false));
    expect(find.byType(MusicMiniPlayer), findsNothing);
    await tester.pumpWidget(page());
    expect(find.text('共享播放'), findsOneWidget);

    controller.current = null;
    controller.notifyListeners();
    await tester.pump();
    expect(find.byType(MusicMiniPlayer), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('播放卡片随页面显示，设置及其子页面隐藏', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MusicMiniPlayer), findsOneWidget);
    await tester.tap(find.text('搜索歌曲或歌手'));
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsOneWidget);
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放页'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('player_page'))).height,
      600,
    );
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsOneWidget);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsNothing);
    await tester.ensureVisible(find.text('音源与音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsOneWidget);

    controller.sources = [];
    controller.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索歌曲或歌手'));
    await tester.pumpAndSettle();
    expect(find.text('发现喜欢的音乐'), findsOneWidget);
    expect(find.byType(MusicMiniPlayer), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('歌单详情提供播放卡片，全屏播放页支持下滑关闭', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final controller = SearchTestController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    final playlist = PlaylistEntry.fromCeru({
      'ref': {'id': 'playlist', 'providerId': 'test'},
      'title': '测试歌单',
    }, 'test');
    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistDetail(music: controller, playlist: playlist),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MusicMiniPlayer), findsOneWidget);
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放页'), findsOneWidget);
    final playerPage = find.byKey(const ValueKey('player_page'));
    expect(tester.getTopLeft(playerPage).dy, 0);
    expect(tester.getSize(playerPage).height, 600);
    final dragIndicator = find.byKey(const ValueKey('player_drag_indicator'));
    expect(tester.getTopLeft(dragIndicator).dy, greaterThan(44));
    expect(find.text('下滑关闭'), findsNothing);
    await tester.drag(dragIndicator, const Offset(0, 160));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放页'), findsNothing);
    expect(find.byType(MusicMiniPlayer), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('播放页进度时间中间可以切换本首歌音质', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 667);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = SongQualityUiController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MusicMiniPlayer(music: controller)),
        ),
      ),
    );
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    final qualityButton = find.byTooltip('切换音质');
    expect(qualityButton, findsOneWidget);
    final page = tester.getRect(find.byKey(const ValueKey('player_page')));
    expect(
      (tester.getCenter(qualityButton).dx - page.center.dx).abs(),
      lessThan(2),
    );
    await tester.tap(qualityButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final menu = find.byKey(const ValueKey('song_quality_menu'));
    final playerScheme = Theme.of(tester.element(qualityButton)).colorScheme;
    expect(tester.widget<Material>(menu).color, playerScheme.surfaceContainer);
    final initialTop = tester.getTopLeft(menu).dy;
    await tester.pumpAndSettle();
    expect(initialTop, greaterThan(tester.getTopLeft(menu).dy));
    expect(find.text('标准'), findsOneWidget);
    expect(find.text('无损'), findsOneWidget);
    final buttonTop = tester.getTopLeft(qualityButton).dy;
    expect(tester.getBottomLeft(find.text('无损')).dy, lessThan(buttonTop));
    expect(tester.getBottomLeft(find.text('标准')).dy, lessThan(buttonTop));
    await tester.tap(find.text('无损'));
    await tester.pumpAndSettle();
    expect(controller.quality, 'flac');
    expect(
      find.descendant(of: qualityButton, matching: find.text('无损')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('下载'));
    await tester.pumpAndSettle();
    expect(find.text('选择下载音质'), findsOneWidget);
    expect(
      tester
          .widget<ListTile>(
            find
                .ancestor(
                  of: find.text('无损').last,
                  matching: find.byType(ListTile),
                )
                .first,
          )
          .selected,
      isTrue,
    );
    await tester.tap(find.text('标准'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ListTile>(
            find
                .ancestor(of: find.text('标准'), matching: find.byType(ListTile))
                .first,
          )
          .selected,
      isTrue,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载音质面板立即打开，读取记录后检查已下载音质', (tester) async {
    final controller = DownloadFeedbackController()
      ..sources = [
        const MusicSource(
          id: 'source-a',
          name: '音源',
          version: '',
          author: '',
          pluginId: 'plugin',
          platforms: [
            CeruProvider(
              id: 'wy',
              name: '网易云',
              protocols: ['music.resolve@1'],
              qualities: ['128k', 'flac'],
            ),
          ],
        ),
      ];
    const song = Song(
      id: 'target',
      title: '歌曲',
      artist: '歌手',
      source: 'wy',
      sourceId: 'source-a',
      raw: {
        'metadata': {
          'qualities': ['128k', 'flac'],
        },
      },
    );
    final pending = Completer<void>();
    controller.downloads.pendingLoad = pending;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSongDownload(context, controller, song),
              child: const Text('打开下载'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开下载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('选择下载音质'), findsOneWidget);
    expect(find.text('正在读取下载任务…'), findsOneWidget);
    await tester.tap(find.text('无损'));
    final download = find.widgetWithText(FilledButton, '下载');
    expect(tester.widget<FilledButton>(download).onPressed, isNull);

    controller.downloads.existing.add(
      DownloadTask(id: 'existing', song: song, quality: 'flac')
        ..status = DownloadStatus.completed,
    );
    pending.complete();
    await tester.pump();
    expect(find.text('已下载'), findsOneWidget);
    expect(tester.widget<FilledButton>(download).onPressed, isNull);
    await tester.tap(find.text('标准'));
    await tester.pump();
    expect(tester.widget<FilledButton>(download).onPressed, isNotNull);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(controller.downloads.selectedSong, same(song));
    expect(controller.downloads.selectedQuality, '128k');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('歌曲菜单下载指定歌曲并复用音质选择与下载状态', (tester) async {
    final controller = DownloadFeedbackController()
      ..sources = [
        const MusicSource(
          id: 'source-a',
          name: '音源',
          version: '',
          author: '',
          pluginId: 'plugin',
          platforms: [
            CeruProvider(
              id: 'wy',
              name: '网易云',
              protocols: ['music.resolve@1'],
              qualities: ['128k', '320k', 'flac'],
            ),
          ],
        ),
      ]
      ..current = const Song(
        id: 'current',
        title: '正在播放',
        artist: '歌手',
        source: 'test',
      );
    const target = Song(
      id: 'target',
      title: '歌单里的歌曲',
      artist: '歌手',
      source: 'wy',
      sourceId: 'source-a',
      raw: {
        'metadata': {
          'qualities': ['128k', 'flac'],
        },
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: QueueSongTile(
              music: controller,
              song: target,
              child: const ListTile(title: Text('歌单里的歌曲')),
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.text('歌单里的歌曲'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, '下载'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '下载'));
    await tester.pumpAndSettle();
    expect(find.text('选择下载音质'), findsOneWidget);
    final downloadSheet = find.byType(BottomSheet);
    expect(tester.widget<BottomSheet>(downloadSheet).showDragHandle, isTrue);
    await tester.dragFrom(
      tester.getTopLeft(downloadSheet) + const Offset(200, 20),
      const Offset(0, 300),
    );
    await tester.pumpAndSettle();
    expect(find.text('选择下载音质'), findsNothing);
    expect(controller.downloads.selectedSong, isNull);
    await tester.longPress(find.text('歌单里的歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '下载'));
    await tester.pumpAndSettle();
    expect(find.text('标准'), findsOneWidget);
    expect(find.text('无损'), findsOneWidget);
    expect(find.text('超高'), findsNothing);
    final defaultTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, '标准'),
    );
    expect(defaultTile.selected, isTrue);
    await tester.tap(find.text('无损'));
    await tester.tap(find.widgetWithText(FilledButton, '下载'));
    await tester.pumpAndSettle();
    expect(controller.downloads.selectedSong, same(target));
    expect(controller.downloads.selectedQuality, 'flac');
    expect(controller.current?.id, 'current');
    expect(find.text('已添加到下载队列'), findsOneWidget);

    controller.downloads.existing.add(
      DownloadTask(id: 'target-task', song: target, quality: 'flac')
        ..status = DownloadStatus.completed,
    );
    await tester.longPress(find.text('歌单里的歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '下载'));
    await tester.pumpAndSettle();
    expect(find.text('已下载'), findsOneWidget);
    await tester.tap(find.text('查看').last);
    await tester.pumpAndSettle();
    expect(find.text('下载管理'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('download_task_target-task')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('播放器确认下载后在底部显示结果并打开下载管理', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 667);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = DownloadFeedbackController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    final notifications = GlobalNotificationController();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => GlobalNotifications(
            controller: notifications,
            child: Stack(
              children: [
                child!,
                GlobalNotificationView(controller: notifications),
              ],
            ),
          ),
          home: Scaffold(
            body: Center(child: MusicMiniPlayer(music: controller)),
          ),
        ),
      ),
    );
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();

    Future<void> confirmDownload() async {
      await tester.tap(find.byTooltip('下载'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '下载'));
      await tester.pumpAndSettle();
    }

    await confirmDownload();
    expect(controller.downloads.selectedQuality, '320k');
    expect(find.text('已添加到下载队列'), findsOneWidget);
    expect(find.text('查看'), findsOneWidget);
    expect(tester.getTopLeft(find.text('已添加到下载队列')).dy, greaterThan(400));
    expect(find.byKey(const ValueKey('player_page')), findsOneWidget);
    controller.downloads.added = false;
    await confirmDownload();
    expect(find.text('该音质已在下载管理中'), findsOneWidget);
    controller.downloads.fail = true;
    await confirmDownload();
    expect(find.text('添加下载任务失败'), findsOneWidget);
    controller.downloads.fail = false;
    controller.downloads.added = true;
    controller.downloads.existing.add(
      DownloadTask(id: '1', song: controller.current!, quality: '320k')
        ..status = DownloadStatus.completed,
    );
    await tester.tap(find.byTooltip('下载'));
    await tester.pumpAndSettle();
    expect(find.text('已下载'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '下载'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('无损'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '下载'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, '下载'));
    await tester.pumpAndSettle();
    expect(controller.downloads.selectedQuality, 'flac');
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.text('下载管理'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is PlatformIcon && widget.id == 'test',
      ),
      findsOneWidget,
    );
    expect(find.text('超高'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    notifications.dispose();
    controller.dispose();
  });

  testWidgets('已下载音质可查看并定位到下载管理中的对应任务', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 667);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = DownloadFeedbackController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'tx',
      );
    for (var i = 0; i < 25; i++) {
      controller.downloads.existing.add(
        DownloadTask(
          id: '$i',
          song: Song(id: '$i', title: '歌曲$i', artist: '歌手', source: 'kw'),
          quality: '320k',
        )..status = DownloadStatus.completed,
      );
    }
    controller.downloads.existing.add(
      DownloadTask(id: 'target', song: controller.current!, quality: '320k')
        ..status = DownloadStatus.completed,
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: MusicMiniPlayer(music: controller)),
        ),
      ),
    );
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('下载'));
    await tester.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('HQ高品质'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    expect(find.descendant(of: row, matching: find.text('查看')), findsOneWidget);
    await tester.tap(find.descendant(of: row, matching: find.text('查看')));
    await tester.pumpAndSettle();
    expect(find.text('下载管理'), findsOneWidget);
    final target = find.byKey(const ValueKey('download_task_target'));
    expect(target, findsOneWidget);
    expect(
      tester
          .widget<Card>(
            find.descendant(of: target, matching: find.byType(Card)),
          )
          .shape,
      isNull,
    );
    expect(tester.getTopLeft(target).dy, greaterThanOrEqualTo(0));
    expect(tester.getBottomLeft(target).dy, lessThanOrEqualTo(667));
    expect(
      find.descendant(
        of: target,
        matching: find.byWidgetPredicate(
          (widget) => widget is PlatformIcon && widget.id == 'tx',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: target, matching: find.text('HQ高品质')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载管理以 MB 显示已知文件大小', (tester) async {
    final controller = DownloadFeedbackController();
    final downloading = DownloadTask(
      id: '1',
      song: const Song(id: '1', title: '下载中', artist: '歌手', source: 'wy'),
      quality: 'flac',
    )..total = 5 * 1024 * 1024 + 512 * 1024;
    final completed =
        DownloadTask(
            id: '2',
            song: const Song(id: '2', title: '完成', artist: '歌手', source: 'wy'),
            quality: 'flac',
          )
          ..status = DownloadStatus.completed
          ..received = 2 * 1024 * 1024;
    final unknown = DownloadTask(
      id: '3',
      song: const Song(id: '3', title: '未知大小', artist: '歌手', source: 'wy'),
      quality: 'flac',
    )..received = 1024;
    controller.downloads.existing.addAll([downloading, completed, unknown]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );
    expect(find.text('5.50 MB · 0%'), findsOneWidget);
    expect(find.text('2.00 MB'), findsOneWidget);
    expect(find.text('已完成'), findsNothing);
    expect(find.textContaining('文件大小：'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载进度贴在卡片底部，进度及状态变化不改变列表布局', (tester) async {
    final controller = DownloadFeedbackController();
    final task = DownloadTask(
      id: '1',
      song: const Song(id: '1', title: '正在下载', artist: '歌手', source: 'wy'),
      quality: 'flac',
    );
    final next = DownloadTask(
      id: '2',
      song: const Song(id: '2', title: '下一首', artist: '歌手', source: 'wy'),
      quality: 'flac',
    )..status = DownloadStatus.completed;
    controller.downloads.existing.addAll([task, next]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );
    final first = find.byKey(const ValueKey('download_task_1'));
    final second = find.byKey(const ValueKey('download_task_2'));
    final initialSize = tester.getSize(first);
    final initialNextTop = tester.getTopLeft(second);
    final progress = find.descendant(
      of: first,
      matching: find.byType(LinearProgressIndicator),
    );
    final stack = find
        .ancestor(of: progress, matching: find.byType(Stack))
        .first;
    expect(tester.getBottomLeft(progress).dy, tester.getBottomLeft(stack).dy);

    task.total = 100;
    task.received = 50;
    controller.downloads.refresh();
    await tester.pump();
    expect(tester.getSize(first), initialSize);
    expect(tester.getTopLeft(second), initialNextTop);
    expect(tester.widget<LinearProgressIndicator>(progress).value, 0.5);

    task.status = DownloadStatus.completed;
    controller.downloads.refresh();
    await tester.pump();
    expect(tester.getSize(first), initialSize);
    expect(tester.getTopLeft(second), initialNextTop);
    expect(progress, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载音质标签宽度固定，长文字渐隐且平台图标对齐', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 667);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = DownloadFeedbackController();
    for (final (id, quality) in [('1', 'flac'), ('2', '无损母带超高清高解析音质')]) {
      controller.downloads.existing.add(
        DownloadTask(
          id: id,
          song: Song(id: id, title: '歌曲$id', artist: '歌手', source: 'wy'),
          quality: quality,
        )..status = DownloadStatus.completed,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );
    final shortLabel = find.text('无损');
    final longLabel = find.text('无损母带超高清高解析音质');
    expect(tester.getSize(shortLabel).width, tester.getSize(longLabel).width);
    expect(tester.widget<Text>(longLabel).overflow, TextOverflow.fade);
    expect(tester.widget<Text>(longLabel).softWrap, isFalse);
    final icons = find.byWidgetPredicate(
      (widget) => widget is PlatformIcon && widget.id == 'wy',
    );
    expect(icons, findsNWidgets(2));
    expect(tester.getTopLeft(icons.first).dx, tester.getTopLeft(icons.last).dx);
    expect(
      tester.getRect(longLabel).right,
      lessThan(tester.getRect(icons.last).left),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载管理卡片对齐标识和状态，长按振动后可删除', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 667);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final feedback = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') feedback.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final controller = DownloadFeedbackController();
    final completed =
        DownloadTask(
            id: '1',
            song: const Song(
              id: '1',
              title: '难念的经',
              artist: '周华健',
              source: 'wy',
            ),
            quality: 'flac',
          )
          ..status = DownloadStatus.completed
          ..received = 2 * 1024 * 1024;
    final failed = DownloadTask(
      id: '2',
      song: const Song(id: '2', title: '失败歌曲', artist: '歌手', source: 'tx'),
      quality: '320k',
    )..status = DownloadStatus.failed;
    controller.downloads.existing.addAll([completed, failed]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );
    final titleY = tester.getCenter(find.text('难念的经')).dy;
    final platform = find.byWidgetPredicate(
      (widget) => widget is PlatformIcon && widget.id == 'wy',
    );
    expect(platform, findsOneWidget);
    expect(find.text('wy'), findsNothing);
    expect(find.text('tx'), findsNothing);
    expect(tester.getCenter(platform).dy, closeTo(titleY, 3));
    expect(tester.getCenter(find.text('无损')).dy, closeTo(titleY, 3));
    expect(
      tester.getCenter(find.text('2.00 MB')).dy,
      closeTo(tester.getCenter(find.text('周华健')).dy, 3),
    );
    expect(
      tester.getRect(find.text('难念的经')).right,
      lessThan(tester.getRect(find.text('无损')).left),
    );
    expect(
      tester.getRect(find.text('无损')).right,
      lessThan(tester.getRect(platform).left),
    );
    expect(
      tester.getRect(find.text('周华健')).right,
      lessThan(tester.getRect(find.text('2.00 MB')).left),
    );
    expect(
      tester.getRect(platform).right,
      closeTo(tester.getRect(find.text('2.00 MB')).right, 1),
    );
    expect(find.byTooltip('删除下载'), findsNothing);
    await tester.tap(find.byTooltip('重试下载'));
    expect(controller.downloads.retried, same(failed));
    await tester.longPress(find.text('难念的经'));
    await tester.pumpAndSettle();
    expect(feedback.single.arguments, 'HapticFeedbackType.mediumImpact');
    final action = find.widgetWithText(ListTile, '删除下载');
    expect(action, findsOneWidget);
    expect(
      find.descendant(
        of: action,
        matching: find.byIcon(Icons.delete_outline_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(controller.downloads.removed, same(completed));
    expect(find.text('难念的经'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载歌曲单击加入播放列表，双击播放并飞向对应按钮', (tester) async {
    final controller = DownloadFeedbackController()
      ..current = const Song(
        id: 'current',
        title: '当前歌曲',
        artist: '歌手',
        source: 'wy',
      );
    final task = DownloadTask(
      id: '1',
      song: const Song(id: '1', title: '本地歌曲', artist: '歌手', source: 'wy'),
      quality: 'flac',
    )..status = DownloadStatus.completed;
    controller.downloads.existing.add(task);
    await tester.pumpWidget(
      MaterialApp(
        home: MusicPageScaffold(
          music: controller,
          body: DownloadsView(music: controller),
        ),
      ),
    );
    final flight = find.byKey(const ValueKey('queue_add_flight'));
    await tester.tap(find.text('本地歌曲'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(controller.queue.map((song) => song.id), ['1']);
    expect(find.byType(SnackBar), findsNothing);
    expect(flight, findsOneWidget);
    final queueTarget = tester.getCenter(find.byTooltip('播放列表'));
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - queueTarget).distance, lessThan(3));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    await tester.tap(find.text('本地歌曲'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(controller.queue.map((song) => song.id), ['1']);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();

    await tester.tap(find.text('本地歌曲'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('本地歌曲'));
    await tester.pump();
    await tester.pump();
    expect(controller.played, same(task));
    expect(flight, findsOneWidget);
    final playbackTarget = tester.getCenter(
      find.byKey(const ValueKey('mini_playback_animation_target')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - playbackTarget).distance, lessThan(3));
    expect((tester.getCenter(flight) - queueTarget).distance, greaterThan(30));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('首次播放下载歌曲时等待播放按钮出现后飞入', (tester) async {
    final controller = DownloadFeedbackController()..showCurrentOnPlay = true;
    final pending = Completer<bool>();
    controller.pendingPlayback = pending;
    final task = DownloadTask(
      id: '1',
      song: const Song(id: '1', title: '本地歌曲', artist: '歌手', source: 'wy'),
      quality: 'flac',
    )..status = DownloadStatus.completed;
    controller.downloads.existing.add(task);
    await tester.pumpWidget(
      MaterialApp(
        home: MusicPageScaffold(
          music: controller,
          body: DownloadsView(music: controller),
        ),
      ),
    );
    await tester.tap(find.text('本地歌曲'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('本地歌曲'));
    await tester.pump();
    expect(find.byType(MusicMiniPlayer), findsNothing);
    pending.complete(true);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    final flight = find.byKey(const ValueKey('queue_add_flight'));
    expect(flight, findsOneWidget);
    final target = tester.getCenter(
      find.byKey(const ValueKey('mini_playback_animation_target')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect((tester.getCenter(flight) - target).distance, lessThan(3));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('本地歌曲文件不存在时显示提示', (tester) async {
    final errors = <String>[];
    final subscription = AppErrors.stream.listen(errors.add);
    addTearDown(subscription.cancel);
    final controller = DownloadFeedbackController();
    final pending = Completer<bool>();
    controller.pendingPlayback = pending;
    final task = DownloadTask(
      id: '1',
      song: const Song(id: '1', title: '本地歌曲', artist: '歌手', source: 'wy'),
      quality: 'flac',
    )..status = DownloadStatus.completed;
    controller.downloads.existing.add(task);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );
    await tester.tap(find.text('本地歌曲'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('本地歌曲'));
    await tester.pump();
    expect(controller.played, same(task));
    pending.complete(false);
    await tester.pump();
    await tester.pump();
    expect(errors, contains('本地文件不存在，请重新下载'));
    expect(find.text('本地文件不存在，请重新下载'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载文件缺失时置灰并提供重新下载，双击已下载歌曲走本地播放', (tester) async {
    final controller = DownloadFeedbackController();
    final completed =
        DownloadTask(
            id: '1',
            song: const Song(
              id: '1',
              title: '本地歌曲',
              artist: '歌手',
              source: 'wy',
            ),
            quality: 'flac',
          )
          ..status = DownloadStatus.completed
          ..received = 2 * 1024 * 1024;
    final missing =
        DownloadTask(
            id: '2',
            song: const Song(
              id: '2',
              title: '丢失歌曲',
              artist: '歌手',
              source: 'tx',
            ),
            quality: 'flac',
          )
          ..status = DownloadStatus.missing
          ..received = 2 * 1024 * 1024
          ..error = '文件不存在，可重新下载';
    controller.downloads.existing.addAll([completed, missing]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );

    expect(find.text('文件不存在，可重新下载'), findsNothing);
    expect(find.text('双击播放'), findsNothing);
    final opacity = tester.widget<Opacity>(
      find.ancestor(of: find.text('丢失歌曲'), matching: find.byType(Opacity)),
    );
    expect(opacity.opacity, 0.55);
    final completedCard = find.byKey(const ValueKey('download_task_1'));
    final missingCard = find.byKey(const ValueKey('download_task_2'));
    expect(tester.getSize(missingCard), tester.getSize(completedCard));
    expect(
      tester.getTopLeft(find.text('丢失歌曲')) - tester.getTopLeft(missingCard),
      tester.getTopLeft(find.text('本地歌曲')) - tester.getTopLeft(completedCard),
    );
    final missingArtwork = find.descendant(
      of: missingCard,
      matching: find.byType(Artwork),
    );
    expect(
      tester
          .widget<Opacity>(
            find.ancestor(of: missingArtwork, matching: find.byType(Opacity)),
          )
          .opacity,
      0.55,
    );
    expect(find.byTooltip('重新下载'), findsNothing);
    await tester.longPress(find.text('丢失歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '重新下载'));
    await tester.pumpAndSettle();
    expect(controller.downloads.retried, same(missing));

    await tester.tap(find.text('本地歌曲'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('本地歌曲'));
    await tester.pumpAndSettle();
    expect(controller.played, same(completed));

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('下载列表使用本地封面并为缺少封面的歌曲显示默认图', (tester) async {
    final controller = DownloadFeedbackController();
    final cover = File('${Directory.current.path}/assets/app_icon.png');
    controller.downloads.covers['1'] = cover;
    controller.downloads.existing.addAll([
      DownloadTask(
        id: '1',
        song: const Song(id: '1', title: '有封面', artist: '歌手', source: 'wy'),
        quality: null,
      )..status = DownloadStatus.completed,
      DownloadTask(
        id: '2',
        song: const Song(id: '2', title: '无封面', artist: '歌手', source: 'wy'),
        quality: null,
      )..status = DownloadStatus.completed,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DownloadsView(music: controller)),
      ),
    );
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('download_task_1'));
    final second = find.byKey(const ValueKey('download_task_2'));
    expect(
      tester
          .widget<Artwork>(
            find.descendant(of: first, matching: find.byType(Artwork)),
          )
          .url,
      cover.uri.toString(),
    );
    expect(
      find.descendant(
        of: second,
        matching: find.byIcon(Icons.music_note_rounded),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('音质选项较多时菜单在按钮上方滚动', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = SongQualityUiController()
      ..options = ['128k', '320k', ...List.generate(18, (i) => '音质$i')]
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MusicMiniPlayer(music: controller)),
        ),
      ),
    );
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    final qualityButton = find.byTooltip('切换音质');
    final buttonTop = tester.getTopLeft(qualityButton).dy;
    await tester.tap(qualityButton);
    await tester.pumpAndSettle();
    final menuScroll = find
        .ancestor(of: find.text('标准'), matching: find.byType(Scrollable))
        .first;
    expect(tester.getRect(menuScroll).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(menuScroll).bottom, lessThan(buttonTop));
    await tester.drag(menuScroll, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('音质17'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Windows 应用中的播放页覆盖整个窗口', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );
    await tester.pumpWidget(
      RengarApp(
        controller: controller,
        deviceInfo: const AppDeviceInfo(
          type: DeviceType.pc,
          operatingSystem: 'windows',
          operatingSystemVersion: 'test',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试播放').first);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('最小化'), findsOneWidget);
    expect(find.bySemanticsLabel('最大化或还原'), findsOneWidget);
    expect(find.bySemanticsLabel('关闭窗口'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('windows_title_drag_area')),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('player_page'))),
      const Offset(0, 0) & const Size(1440, 900),
    );
    await tester.tap(find.byTooltip('关闭播放页'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('桌面播放页占满窗口并随窗口大小变化', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = SearchTestController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      );

    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, platform: platform),
          home: Scaffold(
            body: MusicMiniPlayer(music: controller, wideLayout: true),
          ),
        ),
      );
      await tester.tap(find.text('测试播放'));
      await tester.pumpAndSettle();
      for (final size in [const Size(1440, 900), const Size(1024, 700)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(const ValueKey('player_page'))),
          Offset.zero & size,
        );
        expect(
          find.byKey(const ValueKey('wide_player_content')),
          findsOneWidget,
        );
        final cover = tester.getRect(
          find.byKey(const ValueKey('player_cover')),
        );
        final lyrics = tester.getRect(
          find.byKey(const ValueKey('player_lyrics_area')),
        );
        expect(cover.right, lessThan(lyrics.left));
        expect(tester.takeException(), isNull);
      }
      tester.view.physicalSize = const Size(700, 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wide_player_content')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('关闭播放页'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.physicalSize = const Size(1440, 900);
    }
    controller.dispose();
  });

  testWidgets('播放页在不同屏幕高度下完整显示底部控制', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final controller = SearchTestController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      )
      ..lyrics = List.generate(
        10,
        (index) => LyricLine(
          time: Duration(seconds: index + 1),
          content: '歌词 $index',
        ),
      );
    for (final height in [852.0, 667.0]) {
      tester.view.physicalSize = Size(393, height);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: MusicMiniPlayer(music: controller)),
          ),
        ),
      );
      await tester.tap(find.text('测试播放'));
      await tester.pumpAndSettle();
      for (final control in [
        find.byType(Slider),
        find.byTooltip('上一首'),
        find.byTooltip('下一首'),
        find.byIcon(Icons.play_arrow_rounded).last,
      ]) {
        final rect = tester.getRect(control);
        expect(rect.top, greaterThanOrEqualTo(44));
        expect(rect.bottom, lessThanOrEqualTo(height - 34));
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('关闭播放页'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    }
    controller.dispose();
  });

  testWidgets('歌词预览两行，展开后可通过按钮或封面恢复', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final controller = SearchTestController()
      ..current = const Song(
        id: '1',
        title: '测试播放',
        artist: '歌手',
        source: 'test',
      )
      ..lyrics = List.generate(
        10,
        (index) => LyricLine(
          time: Duration(seconds: index + 1),
          content: '歌词 $index',
        ),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: MusicMiniPlayer(music: controller)),
        ),
      ),
    );
    await tester.tap(find.text('测试播放'));
    await tester.pumpAndSettle();
    final area = find.byKey(const ValueKey('player_lyrics_area'));
    final cover = find.byKey(const ValueKey('player_cover'));
    final previewHeight = tester.getSize(area).height;
    final coverBefore = tester.getRect(cover);
    expect(coverBefore.width, greaterThan(250));
    expect(find.text('歌词 0'), findsOneWidget);
    expect(find.text('歌词 1'), findsOneWidget);
    expect(find.text('歌词 2'), findsNothing);

    final playerPage = find.byKey(const ValueKey('player_page'));
    final title = find.descendant(of: playerPage, matching: find.text('测试播放'));
    expect(find.byIcon(Icons.open_in_full_rounded), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('展开歌词')).dy,
      closeTo(tester.getCenter(title).dy, 0.01),
    );
    await tester.tap(find.byTooltip('展开歌词'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getSize(area).height, greaterThan(previewHeight));
    expect(tester.getSize(cover).width, lessThan(coverBefore.width));
    await tester.pumpAndSettle();
    expect(tester.getSize(area).height, greaterThan(previewHeight * 3));
    expect(tester.getRect(cover).left, lessThan(coverBefore.left));
    final artist = find.descendant(of: playerPage, matching: find.text('歌手'));
    final coverCenter = tester.getCenter(cover).dy;
    final textCenter =
        (tester.getTopLeft(title).dy + tester.getBottomLeft(artist).dy) / 2;
    expect(textCenter, closeTo(coverCenter, 0.01));
    expect(
      tester.getCenter(find.byTooltip('收起歌词')).dy,
      closeTo(coverCenter, 0.01),
    );
    await tester.drag(area, const Offset(0, 160));
    await tester.pumpAndSettle();
    expect(playerPage, findsOneWidget);
    expect(find.byTooltip('收起歌词'), findsOneWidget);
    expect(
      tester.getRect(find.byTooltip('下一首')).bottom,
      lessThanOrEqualTo(818),
    );
    await tester.tap(find.byTooltip('收起歌词'));
    await tester.pumpAndSettle();
    expect(tester.getSize(area).height, previewHeight);
    expect(find.text('歌词 2'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('expand_lyrics')));
    await tester.pumpAndSettle();
    await tester.tap(cover);
    await tester.pumpAndSettle();
    expect(tester.getSize(area).height, previewHeight);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('搜索栏固定，搜索内容短距离上移进入并立即退出', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();

    final originalTop = tester.getTopLeft(find.byType(MusicSearchBar)).dy;
    await tester.tap(find.text('搜索歌曲或歌手'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final page = find.byType(MusicSearchPage);
    final searchBar = find.descendant(
      of: page,
      matching: find.byType(MusicSearchBar),
    );
    final barTop = tester.getTopLeft(searchBar).dy;
    final content = find.byKey(const PageStorageKey('music-search'));
    final enteringTop = tester.getTopLeft(content).dy;
    await tester.pumpAndSettle();
    final settledTop = tester.getTopLeft(content).dy;
    expect(barTop, originalTop);
    expect(tester.getTopLeft(searchBar).dy, originalTop);
    expect(enteringTop, greaterThan(settledTop));
    expect(enteringTop - settledTop, lessThan(50));

    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(page, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('手机和平板电脑搜索返回后保留发现页状态', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    for (final type in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
      tester.view.physicalSize = Size(
        type == DeviceType.mobile ? 390 : 1024,
        800,
      );
      final controller = SearchTestController();
      await tester.pumpWidget(
        RengarApp(
          key: ValueKey(type),
          controller: controller,
          deviceInfo: AppDeviceInfo(
            type: type,
            operatingSystem: 'test',
            operatingSystemVersion: 'test',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final discovery = find.byType(Recommendations, skipOffstage: false);
      final originalState = tester.state(discovery);
      await tester.tap(find.text('搜索歌曲或歌手'));
      await tester.pumpAndSettle();
      expect(tester.state(discovery), same(originalState), reason: '$type');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.state(discovery), same(originalState), reason: '$type');
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }
  });

  testWidgets('各主页面进入搜索时搜索栏位置保持一致', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    for (final type in [DeviceType.mobile, DeviceType.pad, DeviceType.pc]) {
      final wide = type != DeviceType.mobile;
      tester.view.physicalSize = Size(wide ? 1024 : 390, 800);
      final controller = SearchTestController();
      await tester.pumpWidget(
        RengarApp(
          key: ValueKey(type),
          controller: controller,
          deviceInfo: AppDeviceInfo(
            type: type,
            operatingSystem: 'test',
            operatingSystemVersion: 'test',
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final tab in ['发现', '歌单', '我的']) {
        await tester.tap(
          find.descendant(
            of: find.byType(wide ? MusicSidebarNavigation : NavigationBar),
            matching: find.text(tab),
          ),
        );
        await tester.pumpAndSettle();
        final before = tester.getTopLeft(find.byType(MusicSearchBar));
        final hintBefore = tester.getTopLeft(find.text('搜索歌曲或歌手'));
        await tester.tap(find.text('搜索歌曲或歌手'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1));
        expect(
          find.byType(MusicSearchPage),
          findsOneWidget,
          reason: '$type $tab',
        );
        final searchBar = find.descendant(
          of: find.byType(MusicSearchPage),
          matching: find.byType(MusicSearchBar),
        );
        expect(tester.getTopLeft(searchBar), before);
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.getTopLeft(searchBar), before);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(searchBar), before);
        final hintAfter = tester.getTopLeft(find.text('搜索歌曲或歌手'));
        expect(hintAfter.dx, closeTo(hintBefore.dx, 1));
        expect(hintAfter.dy, closeTo(hintBefore.dy, 1));
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byType(MusicSearchBar)), before);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }
  });

  testWidgets('平台图标资源可加载，QQ 和网易云保留多色图层', (tester) async {
    await tester.runAsync(() async {
      for (final id in ['tx', 'wy', 'kg', 'kw', 'mg', 'qs']) {
        final bytes = await rootBundle.load('assets/platform_icons/$id.png');
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 192);
        expect(frame.image.height, 192);
        if (id == 'tx' || id == 'wy') {
          final pixels = (await frame.image.toByteData())!.buffer.asUint8List();
          final counts = <int, int>{};
          for (var i = 0; i < pixels.length; i += 4) {
            if (pixels[i + 3] < 240) continue;
            final color = pixels[i] << 16 | pixels[i + 1] << 8 | pixels[i + 2];
            counts[color] = (counts[color] ?? 0) + 1;
          }
          expect(
            counts.values.where((count) => count > 100).length,
            greaterThanOrEqualTo(2),
          );
        }
        frame.image.dispose();
        codec.dispose();
      }
    });
  });

  testWidgets('三个主页面点击搜索栏进入搜索页，并可切换平台', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('切换搜索平台'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网易云音乐').last);
    await tester.pumpAndSettle();
    expect(controller.selectedProvider, 'wy');

    for (final tab in ['发现', '歌单', '我的']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tap(
        tab == '歌单' ? find.byIcon(Icons.search_rounded) : find.text('搜索歌曲或歌手'),
      );
      await tester.pumpAndSettle();
      expect(find.text('允许插件联网搜索？'), findsNothing);
      expect(find.text('搜索音乐'), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('取消'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(tester.testTextInput.isVisible, isTrue);
      expect(controller.searches, hasLength(['发现', '歌单', '我的'].indexOf(tab)));
      await tester.enterText(find.byType(TextField), '$tab歌曲');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(controller.searches.last, ('$tab歌曲', 'wy'));
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('搜索歌曲或歌手'), findsOneWidget);
    }

    expect(find.text('音源与音质'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('关于 RengarMusic'), findsOneWidget);
    await tester.ensureVisible(find.text('音源与音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(find.text('导入本地音源'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('关于 RengarMusic'), findsOneWidget);
    await tester.tap(find.text('关于 RengarMusic'));
    await tester.pumpAndSettle();
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('RengarMusic'), findsOneWidget);
    expect(find.byKey(const ValueKey('about_version_badge')), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('关于 RengarMusic'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('未导入音源时发现页不进入搜索，歌单页搜索仍可提示', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    await tester.pumpWidget(const RengarApp(deviceInfo: _mobileDevice));
    await tester.pumpAndSettle();
    expect(find.text('音乐，让每一刻更动听'), findsOneWidget);
    await tester.tap(find.text('音乐，让每一刻更动听'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('取消'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('歌单'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索歌曲或歌手'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '测试歌曲');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.text('请先配置音源'), findsOneWidget);
    expect(find.text('请先导入澜音插件'), findsNothing);
    expect(find.text('前往音源'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('请先配置音源'), findsNothing);
  });

  testWidgets('窄屏下三个页面的搜索栏可正常显示', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    final controller = SearchTestController();
    await tester.pumpWidget(
      RengarApp(controller: controller, deviceInfo: _mobileDevice),
    );
    await tester.pumpAndSettle();
    for (final tab in ['发现', '歌单', '我的']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('搜索歌曲或歌手'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets('个人页在桌面随窗口调整列数，收起的侧栏显示提示', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = SearchTestController();
    await tester.pumpWidget(
      RengarApp(
        controller: controller,
        deviceInfo: const AppDeviceInfo(
          type: DeviceType.pc,
          operatingSystem: 'test',
          operatingSystemVersion: 'test',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MusicSidebarNavigation),
        matching: find.text('我的'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('最近播放')).dy,
      tester.getTopLeft(find.text('听歌排行')).dy,
    );
    tester.view.physicalSize = const Size(600, 800);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('最近播放')).dy,
      lessThan(tester.getTopLeft(find.text('听歌排行')).dy),
    );
    expect(find.byTooltip('我的'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets('桌面音源卡片提供可点击操作菜单', (tester) async {
    SharedPreferences.setMockInitialValues({
      UsageStatementGate.preferenceKey: true,
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MultipleSourcesTestController();
    await tester.pumpWidget(
      RengarApp(
        controller: controller,
        deviceInfo: const AppDeviceInfo(
          type: DeviceType.pc,
          operatingSystem: 'test',
          operatingSystemVersion: 'test',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MusicSidebarNavigation),
        matching: find.byIcon(Icons.settings_outlined),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('音源与音质'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('音源操作'), findsWidgets);
    await tester.tap(find.byTooltip('音源操作').first);
    await tester.pumpAndSettle();
    expect(find.text('更新音源'), findsOneWidget);
    expect(find.text('删除音源'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
