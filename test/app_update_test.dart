import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_update.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/about_page.dart';
import 'package:rengar_music/features/global_notifications.dart';
import 'package:rengar_music/features/usage_statement.dart';
import 'package:rengar_music/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

class _FakeAppUpdateService extends AppUpdateService {
  _FakeAppUpdateService({
    required super.platform,
    required this.versionInfo,
    required this.checkResultBuilder,
    this.downloadHandler,
    this.installHandler,
    super.onExitApp,
  });

  final AppVersionInfo versionInfo;
  final Future<UpdateCheckResult> Function() checkResultBuilder;
  final Future<File> Function(
    AppRelease release,
    ReleaseAsset asset,
    void Function(UpdateDownloadProgress progress)? onProgress,
    UpdateCancelToken? cancelToken,
  )?
  downloadHandler;
  final Future<InstallActionResult> Function(File file)? installHandler;

  final List<String> calls = [];

  @override
  Future<AppVersionInfo> getCurrentVersion() async => versionInfo;

  @override
  Future<UpdateCheckResult> checkForUpdate({
    AppVersionInfo? currentVersion,
    bool requireKnownCurrentVersion = false,
  }) async {
    calls.add('checkForUpdate');
    return checkResultBuilder();
  }

  @override
  Future<File> downloadUpdate(
    AppRelease release,
    ReleaseAsset asset, {
    void Function(UpdateDownloadProgress progress)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    calls.add('downloadUpdate:${asset.name}');
    if (downloadHandler != null) {
      return downloadHandler!(release, asset, onProgress, cancelToken);
    }
    throw UnimplementedError();
  }

  @override
  Future<InstallActionResult> installUpdate(File file) async {
    calls.add('installUpdate:${file.path}');
    if (installHandler != null) return installHandler!(file);
    return const InstallActionResult(status: InstallActionStatus.started);
  }

  @override
  Future<void> revealFile(File file) async {
    calls.add('revealFile:${file.path}');
  }

  @override
  Future<void> openUrl(Uri url) async {
    calls.add('openUrl:$url');
  }
}

class _StartupTestMusicController extends MusicController {
  @override
  Future<void> initialize() async {}
}

AppRelease _sampleRelease({
  String tag = 'v1.2.0',
  String version = '1.2.0',
  String notes = '- 新增应用内更新检查\n- 修复 macOS 打包权限问题',
  List<ReleaseAsset>? assets,
}) => AppRelease(
  tagName: tag,
  version: version,
  title: tag,
  notes: notes,
  htmlUrl: Uri.parse(
    'https://github.com/RengarJS/rengar-music/releases/tag/$tag',
  ),
  assets:
      assets ??
      [
        ReleaseAsset(
          name: 'RengarMusic-$version-android-universal.apk',
          downloadUrl: Uri.parse('https://example.com/app.apk'),
          size: 1024 * 1024,
        ),
        ReleaseAsset(
          name: 'RengarMusic-$version-ios-arm-64.ipa',
          downloadUrl: Uri.parse('https://example.com/app.ipa'),
          size: 1024 * 1024,
        ),
        ReleaseAsset(
          name: 'RengarMusic-$version-macos-arm-64.dmg',
          downloadUrl: Uri.parse('https://example.com/app.dmg'),
          size: 1024 * 1024,
        ),
        ReleaseAsset(
          name: 'RengarMusic-$version-windows-x64-setup.exe',
          downloadUrl: Uri.parse('https://example.com/setup.exe'),
          size: 1024 * 1024,
        ),
      ],
);

Widget _wrapAboutPage(
  AppUpdateService service,
  GlobalNotificationController notifications,
) => MaterialApp(
  home: GlobalNotifications(
    controller: notifications,
    child: Scaffold(
      body: Stack(
        children: [
          AboutPage(updateService: service),
          GlobalNotificationView(controller: notifications),
        ],
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppUpdateService core logic', () {
    test('matches release assets per platform and ignores SHA256SUMS', () {
      final assets = [
        ReleaseAsset(
          name: 'SHA256SUMS.txt',
          downloadUrl: Uri.parse('https://example.com/SHA256SUMS.txt'),
        ),
        ..._sampleRelease().assets,
      ];

      expect(
        AppUpdateService.matchAsset(assets, UpdatePlatform.android)?.name,
        'RengarMusic-1.2.0-android-universal.apk',
      );
      expect(
        AppUpdateService.matchAsset(assets, UpdatePlatform.ios)?.name,
        'RengarMusic-1.2.0-ios-arm-64.ipa',
      );
      expect(
        AppUpdateService.matchAsset(assets, UpdatePlatform.macos)?.name,
        'RengarMusic-1.2.0-macos-arm-64.dmg',
      );
      expect(
        AppUpdateService.matchAsset(assets, UpdatePlatform.windows)?.name,
        'RengarMusic-1.2.0-windows-x64-setup.exe',
      );
      expect(AppUpdateService.matchAsset(assets, UpdatePlatform.linux), isNull);
    });

    test('parses SHA256SUMS.txt including leading ./ paths', () {
      final hashA = 'a' * 64;
      final hashB = 'B' * 64;
      final parsed = AppUpdateService.parseSha256Sums(
        '$hashA  ./RengarMusic-1.2.0-macos-arm-64.dmg\n'
        '$hashB *RengarMusic-1.2.0-ios-arm-64.ipa\n',
      );
      expect(parsed['RengarMusic-1.2.0-macos-arm-64.dmg'], hashA);
      expect(parsed['RengarMusic-1.2.0-ios-arm-64.ipa'], 'b' * 64);
    });

    test(
      'reads version from native channel and checks & downloads with SHA-256 verification',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'app_update_test_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        final payload = Uint8List.fromList(
          List<int>.generate(4096, (i) => i % 251),
        );
        final digest = sha256.convert(payload).toString();
        var badHash = false;

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);

        server.listen((request) async {
          final path = request.uri.path;
          if (path == '/latest') {
            final base = 'http://${server.address.host}:${server.port}';
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode({
                  'tag_name': 'v1.1.0',
                  'name': 'v1.1.0',
                  'body': '新增自动更新',
                  'html_url':
                      'https://github.com/RengarJS/rengar-music/releases/tag/v1.1.0',
                  'assets': [
                    {
                      'name': 'RengarMusic-1.1.0-android-universal.apk',
                      'browser_download_url': '$base/app.apk',
                      'size': payload.length,
                    },
                    {
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url': '$base/SHA256SUMS.txt',
                    },
                  ],
                }),
              );
            await request.response.close();
            return;
          }
          if (path == '/SHA256SUMS.txt') {
            final hash = badHash ? '0' * 64 : digest;
            request.response
              ..statusCode = HttpStatus.ok
              ..write('$hash  ./RengarMusic-1.1.0-android-universal.apk\n');
            await request.response.close();
            return;
          }
          if (path == '/app.apk') {
            request.response
              ..statusCode = HttpStatus.ok
              ..contentLength = payload.length
              ..add(payload.sublist(0, 1024))
              ..add(payload.sublist(1024));
            await request.response.close();
            return;
          }
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        });

        const channel = MethodChannel('rengar_music/app_update_unit_test');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getAppVersion') {
                return {'version': '1.0.0', 'buildNumber': '3'};
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );

        final realOverrides = _RealHttpOverrides();
        final service = AppUpdateService(
          channel: channel,
          platform: UpdatePlatform.android,
          httpClientFactory: () => realOverrides.createHttpClient(null),
          tempDirectoryProvider: () async => tempDir,
          latestReleaseUri: Uri.parse(
            'http://${server.address.host}:${server.port}/latest',
          ),
        );

        final version = await service.getCurrentVersion();
        expect(version.displayVersion, 'v1.0.0');

        final check = await service.checkForUpdate(currentVersion: version);
        expect(check.hasUpdate, isTrue);
        expect(check.latestRelease.displayVersion, 'v1.1.0');
        expect(check.latestRelease.notes, '新增自动更新');
        expect(check.asset?.name, 'RengarMusic-1.1.0-android-universal.apk');

        // Mismatched SHA-256 should fail and clean up .part file.
        badHash = true;
        await expectLater(
          service.downloadUpdate(check.latestRelease, check.asset!),
          throwsA(isA<AppUpdateException>()),
        );
        expect(
          File(
            '${tempDir.path}/updates/RengarMusic-1.1.0-android-universal.apk.part',
          ).existsSync(),
          isFalse,
        );

        // Valid SHA-256 should succeed and report progress up to 1.0.
        badHash = false;
        final fractions = <double>[];
        final file = await service.downloadUpdate(
          check.latestRelease,
          check.asset!,
          onProgress: (p) {
            if (p.fraction != null) fractions.add(p.fraction!);
          },
        );
        expect(file.existsSync(), isTrue);
        expect(await file.readAsBytes(), payload);
        expect(fractions.last, 1.0);
      },
    );
  });

  group('AboutPage & update dialog', () {
    testWidgets(
      'shows current version and up-to-date message when no newer release',
      (tester) async {
        final notifications = GlobalNotificationController();
        addTearDown(notifications.dispose);

        final release = _sampleRelease(tag: 'v1.0.0', version: '1.0.0');
        final service = _FakeAppUpdateService(
          platform: UpdatePlatform.macos,
          versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
          checkResultBuilder: () async => UpdateCheckResult(
            currentVersion: const AppVersionInfo(
              version: '1.0.0',
              buildNumber: '3',
            ),
            latestRelease: release,
            hasUpdate: false,
            asset: AppUpdateService.matchAsset(
              release.assets,
              UpdatePlatform.macos,
            ),
            platform: UpdatePlatform.macos,
          ),
        );

        await tester.pumpWidget(_wrapAboutPage(service, notifications));
        await tester.pumpAndSettle();

        expect(find.text('当前版本 v1.0.0'), findsOneWidget);
        expect(find.text('检查更新'), findsOneWidget);

        await tester.tap(find.text('检查更新'));
        await tester.pumpAndSettle();

        expect(find.text('当前已是最新版本（v1.0.0）'), findsWidgets);
        expect(find.byType(AlertDialog), findsNothing);
      },
    );

    testWidgets(
      'shows changelog prompt first, then circular progress and Android install button',
      (tester) async {
        final notifications = GlobalNotificationController();
        addTearDown(notifications.dispose);

        final tempDir = Directory.systemTemp.createTempSync('about_android_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final apk = File('${tempDir.path}/app.apk')..writeAsBytesSync([1, 2, 3]);

        final release = _sampleRelease();
        final asset = AppUpdateService.matchAsset(
          release.assets,
          UpdatePlatform.android,
        );
        final completer = Completer<File>();
        void Function(UpdateDownloadProgress)? emitProgress;

        var installCalls = 0;
        final service = _FakeAppUpdateService(
          platform: UpdatePlatform.android,
          versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
          checkResultBuilder: () async => UpdateCheckResult(
            currentVersion: const AppVersionInfo(
              version: '1.0.0',
              buildNumber: '3',
            ),
            latestRelease: release,
            hasUpdate: true,
            asset: asset,
            platform: UpdatePlatform.android,
          ),
          downloadHandler: (rel, a, onProgress, cancelToken) {
            emitProgress = onProgress;
            onProgress?.call(
              const UpdateDownloadProgress(
                receivedBytes: 500,
                totalBytes: 1000,
              ),
            );
            return completer.future;
          },
          installHandler: (file) async {
            installCalls++;
            if (installCalls == 1) {
              return const InstallActionResult(
                status: InstallActionStatus.permissionRequired,
                message: '请先允许安装未知应用，返回后再次点击“安装更新”',
              );
            }
            return const InstallActionResult(
              status: InstallActionStatus.started,
            );
          },
        );

        await tester.pumpWidget(_wrapAboutPage(service, notifications));
        await tester.pumpAndSettle();

        await tester.tap(find.text('检查更新'));
        await tester.pumpAndSettle();

        // Changelog confirmation dialog should appear before download starts.
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('发现新版本 v1.2.0'),
          ),
          findsOneWidget,
        );
        expect(find.text('更新日志'), findsOneWidget);
        expect(find.textContaining('新增应用内更新检查'), findsOneWidget);
        expect(find.text('暂不更新'), findsOneWidget);
        expect(find.text('立即更新'), findsOneWidget);
        expect(
          service.calls.where((c) => c.startsWith('downloadUpdate')),
          isEmpty,
        );

        // User confirms update -> circular progress dialog starts downloading.
        await tester.tap(find.text('立即更新'));
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const ValueKey('update_circular_progress')),
          findsOneWidget,
        );
        expect(find.text('50%'), findsOneWidget);

        emitProgress?.call(
          const UpdateDownloadProgress(receivedBytes: 1000, totalBytes: 1000),
        );
        completer.complete(apk);
        await tester.pumpAndSettle();

        expect(find.text('安装更新'), findsOneWidget);
        await tester.tap(find.text('安装更新'));
        await tester.pumpAndSettle();

        expect(
          find.text('请先允许安装未知应用，返回后再次点击“安装更新”'),
          findsOneWidget,
        );
        await tester.tap(find.text('安装更新'));
        await tester.pumpAndSettle();
        expect(installCalls, 2);
      },
    );

    testWidgets('iOS shows signing tool open button after download', (
      tester,
    ) async {
      final notifications = GlobalNotificationController();
      addTearDown(notifications.dispose);

      final tempDir = Directory.systemTemp.createTempSync('about_ios_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final ipa = File('${tempDir.path}/app.ipa')..writeAsBytesSync([1, 2, 3]);

      final release = _sampleRelease();
      final asset = AppUpdateService.matchAsset(
        release.assets,
        UpdatePlatform.ios,
      );

      final service = _FakeAppUpdateService(
        platform: UpdatePlatform.ios,
        versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
        checkResultBuilder: () async => UpdateCheckResult(
          currentVersion: const AppVersionInfo(
            version: '1.0.0',
            buildNumber: '3',
          ),
          latestRelease: release,
          hasUpdate: true,
          asset: asset,
          platform: UpdatePlatform.ios,
        ),
        downloadHandler: (rel, a, onProgress, cancelToken) async {
          onProgress?.call(
            const UpdateDownloadProgress(receivedBytes: 100, totalBytes: 100),
          );
          return ipa;
        },
        installHandler: (file) async => const InstallActionResult(
          status: InstallActionStatus.chooserOpened,
        ),
      );

      await tester.pumpWidget(_wrapAboutPage(service, notifications));
      await tester.pumpAndSettle();

      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('立即更新'));
      await tester.pumpAndSettle();

      expect(find.text('使用签名工具打开'), findsOneWidget);
      await tester.tap(find.text('使用签名工具打开'));
      await tester.pumpAndSettle();

      expect(service.calls, contains('installUpdate:${ipa.path}'));
    });

    testWidgets('macOS shows open DMG and reveal in Finder actions', (
      tester,
    ) async {
      final notifications = GlobalNotificationController();
      addTearDown(notifications.dispose);

      final tempDir = Directory.systemTemp.createTempSync('about_macos_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final dmg = File('${tempDir.path}/app.dmg')..writeAsBytesSync([1, 2, 3]);

      final release = _sampleRelease();
      final asset = AppUpdateService.matchAsset(
        release.assets,
        UpdatePlatform.macos,
      );

      final service = _FakeAppUpdateService(
        platform: UpdatePlatform.macos,
        versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
        checkResultBuilder: () async => UpdateCheckResult(
          currentVersion: const AppVersionInfo(
            version: '1.0.0',
            buildNumber: '3',
          ),
          latestRelease: release,
          hasUpdate: true,
          asset: asset,
          platform: UpdatePlatform.macos,
        ),
        downloadHandler: (rel, a, onProgress, cancelToken) async => dmg,
        installHandler: (file) async =>
            const InstallActionResult(status: InstallActionStatus.opened),
      );

      await tester.pumpWidget(_wrapAboutPage(service, notifications));
      await tester.pumpAndSettle();

      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('立即更新'));
      await tester.pumpAndSettle();

      expect(find.text('打开安装包'), findsOneWidget);
      expect(find.text('在访达中显示'), findsOneWidget);

      await tester.tap(find.text('在访达中显示'));
      await tester.pumpAndSettle();
      expect(service.calls, contains('revealFile:${dmg.path}'));

      await tester.tap(find.text('打开安装包'));
      await tester.pumpAndSettle();
      expect(service.calls, contains('installUpdate:${dmg.path}'));
    });

    testWidgets('Windows runs installer and exits app when shouldExit is true', (
      tester,
    ) async {
      final notifications = GlobalNotificationController();
      addTearDown(notifications.dispose);

      final tempDir = Directory.systemTemp.createTempSync('about_win_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final exe = File('${tempDir.path}/setup.exe')..writeAsBytesSync([1, 2, 3]);

      final release = _sampleRelease();
      final asset = AppUpdateService.matchAsset(
        release.assets,
        UpdatePlatform.windows,
      );
      var exited = false;

      final service = _FakeAppUpdateService(
        platform: UpdatePlatform.windows,
        versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
        checkResultBuilder: () async => UpdateCheckResult(
          currentVersion: const AppVersionInfo(
            version: '1.0.0',
            buildNumber: '3',
          ),
          latestRelease: release,
          hasUpdate: true,
          asset: asset,
          platform: UpdatePlatform.windows,
        ),
        downloadHandler: (rel, a, onProgress, cancelToken) async => exe,
        installHandler: (file) async => const InstallActionResult(
          status: InstallActionStatus.started,
          shouldExit: true,
        ),
        onExitApp: () => exited = true,
      );

      await tester.pumpWidget(_wrapAboutPage(service, notifications));
      await tester.pumpAndSettle();

      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('立即更新'));
      await tester.pumpAndSettle();

      expect(find.text('安装更新'), findsOneWidget);
      await tester.tap(find.text('安装更新'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(service.calls, contains('installUpdate:${exe.path}'));
      expect(exited, isTrue);
    });

    testWidgets(
      'falls back to GitHub release page when platform has no package',
      (tester) async {
        final notifications = GlobalNotificationController();
        addTearDown(notifications.dispose);

        final release = _sampleRelease();
        final service = _FakeAppUpdateService(
          platform: UpdatePlatform.linux,
          versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
          checkResultBuilder: () async => UpdateCheckResult(
            currentVersion: const AppVersionInfo(
              version: '1.0.0',
              buildNumber: '3',
            ),
            latestRelease: release,
            hasUpdate: true,
            asset: null,
            platform: UpdatePlatform.linux,
          ),
        );

        await tester.pumpWidget(_wrapAboutPage(service, notifications));
        await tester.pumpAndSettle();

        await tester.tap(find.text('检查更新'));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('发现新版本 v1.2.0'),
          ),
          findsOneWidget,
        );
        expect(find.text('更新日志'), findsOneWidget);
        expect(find.text('前往发布页'), findsOneWidget);
        expect(find.text('复制链接'), findsOneWidget);

        await tester.tap(find.text('前往发布页'));
        await tester.pumpAndSettle();
        expect(service.calls, contains('openUrl:${release.htmlUrl}'));
      },
    );
  });

  group('Startup app update check', () {
    testWidgets(
      'prompts with changelog on startup and lets user dismiss or start update',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          UsageStatementGate.preferenceKey: true,
        });
        final tempDir = Directory.systemTemp.createTempSync('startup_upd_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final dmg = File('${tempDir.path}/app.dmg')..writeAsBytesSync([1, 2, 3]);

        final release = _sampleRelease(notes: '启动更新日志测试内容');
        final asset = AppUpdateService.matchAsset(
          release.assets,
          UpdatePlatform.macos,
        );

        for (final accept in [false, true]) {
          final controller = _StartupTestMusicController();
          final service = _FakeAppUpdateService(
            platform: UpdatePlatform.macos,
            versionInfo: const AppVersionInfo(version: '1.0.0', buildNumber: '3'),
            checkResultBuilder: () async => UpdateCheckResult(
              currentVersion: const AppVersionInfo(
                version: '1.0.0',
                buildNumber: '3',
              ),
              latestRelease: release,
              hasUpdate: true,
              asset: asset,
              platform: UpdatePlatform.macos,
            ),
            downloadHandler: (rel, a, onProgress, cancelToken) async => dmg,
          );

          await tester.pumpWidget(
            RengarApp(controller: controller, appUpdateService: service),
          );
          await tester.pumpAndSettle();

          expect(find.text('发现新版本 v1.2.0'), findsOneWidget);
          expect(find.text('启动更新日志测试内容'), findsOneWidget);

          if (!accept) {
            await tester.tap(find.text('暂不更新'));
            await tester.pumpAndSettle();
            expect(find.text('发现新版本 v1.2.0'), findsNothing);
            expect(
              service.calls.where((c) => c.startsWith('downloadUpdate')),
              isEmpty,
            );
          } else {
            await tester.tap(find.text('立即更新'));
            await tester.pumpAndSettle();
            expect(find.text('打开安装包'), findsOneWidget);
            expect(
              service.calls,
              contains('downloadUpdate:${asset!.name}'),
            );
          }

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          controller.dispose();
        }
      },
    );
  });
}
