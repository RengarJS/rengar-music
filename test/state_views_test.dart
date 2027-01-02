import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/diagnostic_log.dart';
import 'package:rengar_music/core/downloads.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/core/local_playlists.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/diagnostic_log_page.dart';
import 'package:rengar_music/features/downloads_page.dart';
import 'package:rengar_music/features/local_playlists.dart';
import 'package:rengar_music/features/widgets/paged_scroll_view.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_icons/solar_icons.dart';

class _FakeDownloads extends ChangeNotifier implements DownloadManager {
  _FakeDownloads([this.tasks = const []]);

  int retryCalls = 0;

  @override
  final List<DownloadTask> tasks;

  @override
  bool get canChangeDirectory => false;

  @override
  Future<void> verifyFiles() async {}

  @override
  Future<File?> coverFor(DownloadTask task) async => null;

  @override
  Future<void> retry(DownloadTask task) async {
    retryCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMusic extends ChangeNotifier implements MusicController {
  _FakeMusic({this.cloudError, DownloadManager? downloads})
    : downloads = downloads ?? _FakeDownloads();

  int syncCalls = 0;

  @override
  List<LocalPlaylist> get cloudPlaylists => const [];

  @override
  List<LocalPlaylist> get localPlaylists => const [LocalPlaylist.local];

  @override
  final String? cloudError;

  @override
  bool get cloudLoading => false;

  @override
  final DownloadManager downloads;

  @override
  String qualityName(Song song, String? quality) => quality ?? '默认音质';

  @override
  Future<void> syncCloudData({bool force = false}) async {
    syncCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecoveringLog extends DiagnosticLog {
  _RecoveringLog() : super(directory: () async => throw StateError('unused'));

  int reads = 0;

  @override
  Future<String> read() async {
    reads++;
    await Future<void>.delayed(Duration.zero);
    if (reads == 1) throw StateError('read failed');
    return '';
  }
}

class _StaticLog extends DiagnosticLog {
  _StaticLog(this.content)
    : super(directory: () async => throw StateError('unused'));

  final String content;

  @override
  Future<String> read() async => content;
}

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) =>
    ProviderScope(
      child: MaterialApp(
        theme: buildAppTheme(AppThemeColor.springGreen, brightness),
        home: Scaffold(body: child),
      ),
    );

void main() {
  tearDown(() {
    GlassSettings.current.value = const GlassSettings();
  });

  testWidgets('RetryRefreshButton 渲染刷新图标并触发回调（兼容液态玻璃开关与深浅主题）', (tester) async {
    var tapped = 0;
    for (final enabled in [true, false]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        GlassSettings.current.value = GlassSettings(enabled: enabled);
        await tester.pumpWidget(
          _wrap(
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RetryRefreshButton(
                    tooltip: '重新加载',
                    onPressed: () => tapped++,
                  ),
                  RetryRefreshButton.compact(
                    tooltip: '紧凑重试',
                    onPressed: () => tapped++,
                  ),
                ],
              ),
            ),
            brightness: brightness,
          ),
        );
        expect(find.byIcon(SolarIconsOutline.refresh), findsNWidgets(2));
        await tester.tap(find.byTooltip('重新加载'));
        await tester.tap(find.byTooltip('紧凑重试'));
        expect(tester.takeException(), isNull);
      }
    }
    expect(tapped, 8);
  });

  testWidgets('EmptyStateView 标准、卡片与紧凑样式在窄屏和宽屏下均正常渲染', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in [const Size(320, 640), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      for (final enabled in [true, false]) {
        GlassSettings.current.value = GlassSettings(enabled: enabled);
        await tester.pumpWidget(
          _wrap(
            ListView(
              padding: const EdgeInsets.all(16),
              children: const [
                EmptyStateView(
                  icon: SolarIconsOutline.musicNotes,
                  title: '暂无歌曲',
                  subtitle: '去发现喜欢的音乐吧',
                ),
                EmptyStateView(
                  icon: SolarIconsOutline.playlistMinimalistic2,
                  title: '暂无歌单',
                  subtitle: '换个分类看看',
                  framed: true,
                ),
                EmptyStateView.compact(
                  icon: SolarIconsOutline.heart,
                  title: '暂无收藏歌单',
                  subtitle: '收藏喜欢的歌单后会显示在这里',
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('暂无歌曲'), findsOneWidget);
        expect(find.text('暂无歌单'), findsOneWidget);
        expect(find.text('暂无收藏歌单'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('PagedScrollView 加载更多失败时显示刷新图标并支持重试', (tester) async {
    var loadCalls = 0;
    await tester.pumpWidget(
      _wrap(
        PagedScrollView(
          loading: false,
          failed: true,
          onLoadMore: () async => loadCalls++,
          slivers: const [SliverToBoxAdapter(child: SizedBox(height: 120))],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(SolarIconsOutline.refresh), findsOneWidget);
    expect(find.text('加载失败，点击重试'), findsNothing);
    await tester.tap(find.byType(RetryRefreshButton));
    await tester.pumpAndSettle();
    expect(loadCalls, 1);
  });

  testWidgets('未登录歌单页保留本地歌曲并提供云端登录入口', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    addTearDown(Portal.resetForTest);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    for (final width in [320.0, 1200.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          _wrap(
            SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: LocalPlaylists(
                music: _FakeMusic(),
                wideLayout: width > 600,
              ),
            ),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('本地歌曲'), findsOneWidget);
        expect(find.text('云端歌单'), findsOneWidget);
        expect(find.text('自建歌单'), findsNothing);
        expect(find.text('收藏歌单'), findsNothing);
        expect(find.text('新建歌单'), findsNothing);
        expect(find.text('立即登录'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
    await tester.tap(find.text('立即登录'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LocalPlaylists 空歌单使用紧凑空状态，同步失败使用刷新图标重试', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Portal.resetForTest();
    addTearDown(Portal.resetForTest);
    await Portal.acceptLogin({
      'id': 1,
      'email': 'test@example.com',
      'token': 'token',
    });

    final emptyMusic = _FakeMusic();
    await tester.pumpWidget(
      _wrap(
        SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: LocalPlaylists(music: emptyMusic),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(EmptyStateView), findsNWidgets(2));
    expect(find.text('暂无自建歌单'), findsOneWidget);
    expect(find.text('暂无收藏歌单'), findsOneWidget);

    final errorMusic = _FakeMusic(cloudError: '网络异常');
    await tester.pumpWidget(
      _wrap(
        SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: LocalPlaylists(music: errorMusic),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsNothing);
    expect(find.byTooltip('重新同步'), findsOneWidget);
    await tester.tap(find.byTooltip('重新同步'));
    await tester.pumpAndSettle();
    expect(errorMusic.syncCalls, 1);
  });

  for (final type in [DeviceType.pad, DeviceType.pc, DeviceType.mobile]) {
    testWidgets('下载列表按设备和可用宽度排列 $type', (tester) async {
      final task = DownloadTask(
        id: 'wide',
        song: const Song(id: '1', title: '夜曲', artist: '周杰伦', source: 'tx'),
        quality: '320k',
      )..status = DownloadStatus.failed;
      final music = _FakeMusic(downloads: _FakeDownloads([task]));
      for (final width in [760.0, 360.0]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              deviceInfoProvider.overrideWithValue(
                AppDeviceInfo(
                  type: type,
                  operatingSystem: 'test',
                  operatingSystemVersion: '',
                  isSimulator: true,
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: width,
                  child: DownloadsView(music: music),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final title = tester.getCenter(find.text('夜曲'));
        final artist = tester.getCenter(find.text('周杰伦'));
        expect(
          title.dy == artist.dy,
          type != DeviceType.mobile && width == 760,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('DownloadsView 空列表显示空状态 UI，失败任务显示刷新重试图标', (tester) async {
    final emptyMusic = _FakeMusic();
    await tester.pumpWidget(_wrap(DownloadsView(music: emptyMusic)));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyStateView), findsOneWidget);
    expect(find.text('暂无下载任务'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final failedTask = DownloadTask(
      id: 'task-1',
      song: const Song(id: '1', title: '夜曲', artist: '周杰伦', source: 'tx'),
      quality: '320k',
    )..status = DownloadStatus.failed;
    final downloads = _FakeDownloads([failedTask]);
    final music = _FakeMusic(downloads: downloads);
    await tester.pumpWidget(_wrap(DownloadsView(music: music)));
    await tester.pumpAndSettle();
    expect(find.byType(RetryRefreshButton), findsOneWidget);
    await tester.tap(find.byTooltip('重试下载'));
    await tester.pumpAndSettle();
    expect(downloads.retryCalls, 1);
  });

  testWidgets('DiagnosticLogPage 读取失败显示刷新重试图标，重试后展示空日志状态', (tester) async {
    final log = _RecoveringLog();
    await tester.pumpWidget(_wrap(DiagnosticLogPage(log: log)));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyStateView), findsOneWidget);
    expect(find.text('读取日志失败'), findsOneWidget);
    expect(find.byTooltip('重新读取'), findsOneWidget);
    expect(log.reads, 1);

    await tester.tap(find.byTooltip('重新读取'));
    await tester.pumpAndSettle();
    expect(log.reads, 2);
    expect(find.byType(EmptyStateView), findsOneWidget);
    expect(find.text('暂无日志'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DiagnosticLogPage 日志条目操作按钮使用玻璃图标按钮并支持展开收起', (tester) async {
    final log = _StaticLog('[2026-12-31T16:42:38] 应用错误\n详细堆栈内容');
    await tester.pumpWidget(_wrap(DiagnosticLogPage(log: log)));
    await tester.pumpAndSettle();

    expect(find.byType(InsetGlassIconButton), findsNWidgets(2));
    expect(find.byTooltip('复制此条日志'), findsOneWidget);
    expect(find.byTooltip('收起日志详情'), findsOneWidget);
    expect(find.text('详细堆栈内容'), findsOneWidget);

    await tester.tap(find.byTooltip('收起日志详情'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('展开日志详情'), findsOneWidget);
    expect(find.text('详细堆栈内容'), findsNothing);

    await tester.tap(find.byTooltip('展开日志详情'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('收起日志详情'), findsOneWidget);
    expect(find.text('详细堆栈内容'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
