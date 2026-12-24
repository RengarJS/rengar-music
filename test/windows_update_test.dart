import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/app_update.dart';

void main() {
  const name = 'RengarMusic-2.0.4-windows-x64-setup.exe';
  final hash = sha256.convert([1, 2, 3]).toString();
  ReleaseAsset package(String filename, {String? digest}) => ReleaseAsset(
    name: filename,
    downloadUrl: Uri.https('github.com', filename),
    sha256Digest: digest,
    size: 3,
  );

  test('Windows accepts only the matching x64 installer', () {
    final assets = [
      package('other.exe'),
      package(name.replaceFirst('x64', 'arm64')),
      package(name.replaceFirst('2.0.4', '2.0.3')),
    ];
    ReleaseAsset? match() => AppUpdateService.matchAsset(
      assets,
      UpdatePlatform.windows,
      version: '2.0.4',
    );
    expect(match(), isNull);
    assets.add(package(name, digest: hash));
    expect(match(), assets.last);
  });

  test('Windows rejects missing digest and changes after download', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/updates/$name');
    await file.create(recursive: true);
    await file.writeAsBytes([1, 2, 3]);
    final service = AppUpdateService(
      platform: UpdatePlatform.windows,
      tempDirectoryProvider: () async => root,
    );
    final release = AppRelease.fromGitHubJson({'tag_name': 'v2.0.4'});
    await expectLater(
      service.downloadUpdate(release, package(name)),
      throwsA(isA<AppUpdateException>()),
    );
    final asset = package(name, digest: hash);
    final cached = await service.downloadUpdate(release, asset);
    await cached.writeAsBytes([3, 2, 1]);
    await expectLater(
      service.installUpdate(cached, asset: asset),
      throwsA(isA<AppUpdateException>()),
    );
  });
}
