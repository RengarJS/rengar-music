import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/app_update.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const name = 'RengarMusic-2.0.4-android-arm64.apk';
  final hash = 'a' * 64;
  ReleaseAsset package(String filename, {String? digest}) => ReleaseAsset(
    name: filename,
    downloadUrl: Uri.https('github.com', filename),
    sha256Digest: digest,
    size: 3,
  );

  test('Android matches only the release ARM64 APK', () {
    final assets = [
      package('other.apk'),
      package(name.replaceFirst('arm64', 'x86')),
      package(name.replaceFirst('2.0.4', '2.0.3')),
    ];
    ReleaseAsset? match() => AppUpdateService.matchAsset(
      assets,
      UpdatePlatform.android,
      version: '2.0.4',
    );
    expect(match(), isNull);
    assets.add(package(name, digest: hash));
    expect(match(), assets.last);
  });

  test(
    'Android rejects missing digest and passes trusted digest to installer',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/updates/$name');
      await file.create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
      const channel = MethodChannel('test/android-update');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'installUpdate');
        expect(call.arguments, {'path': file.path, 'sha256': hash});
        return {'status': 'permission_required'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = AppUpdateService(
        channel: channel,
        platform: UpdatePlatform.android,
        tempDirectoryProvider: () async => root,
      );
      final release = AppRelease.fromGitHubJson({'tag_name': 'v2.0.4'});
      await expectLater(
        service.downloadUpdate(release, package(name)),
        throwsA(isA<AppUpdateException>()),
      );
      final result = await service.installUpdate(
        file,
        asset: package(name, digest: hash),
      );
      expect(result.status, InstallActionStatus.permissionRequired);
      expect(result.shouldExit, isFalse);
    },
  );
}
