import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/app_update.dart';

void main() {
  final digest = 'a' * 64;
  ReleaseAsset asset(String name, String hash) => ReleaseAsset.fromJson({
    'name': name,
    'browser_download_url': 'https://github.com/example/$name',
    'digest': 'sha256:$hash',
    'size': 3,
  });

  test('macOS selects only the matching ARM64 release', () {
    final packages = [
      asset('RengarMusic-2.0.4-macos-x64.dmg', digest),
      asset('RengarMusic-2.0.3-macos-arm-64.dmg', digest),
    ];
    ReleaseAsset? match() => AppUpdateService.matchAsset(
      packages,
      UpdatePlatform.macos,
      version: '2.0.4',
    );
    expect(match(), isNull);
    packages.add(asset('RengarMusic-2.0.4-macos-arm-64.dmg', digest));
    expect(match()?.sha256Digest, digest);
  });

  test('invalid GitHub digest rejects even a same-size cached DMG', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final package = asset('RengarMusic-2.0.4-macos-arm-64.dmg', 'invalid');
    final cached = File('${root.path}/updates/${package.name}');
    await cached.create(recursive: true);
    await cached.writeAsString('abc');
    final service = AppUpdateService(
      platform: UpdatePlatform.macos,
      tempDirectoryProvider: () async => root,
    );
    final release = AppRelease.fromGitHubJson({'tag_name': 'v2.0.4'});
    await expectLater(
      service.downloadUpdate(release, package),
      throwsA(isA<AppUpdateException>()),
    );
  });
}
