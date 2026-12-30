import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rengar_music/core/file_location.dart';
import 'package:rengar_music/core/music.dart';

import 'request_retry.dart';

enum UpdatePlatform { android, ios, macos, windows, linux, other }

enum UpdateInstallMode {
  directInstall,
  iosSigningTool,
  macosDiskImage,
  revealFile,
  openReleasePage,
}

enum InstallActionStatus { started, opened, permissionRequired, chooserOpened }

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();
}

class AppVersionInfo {
  const AppVersionInfo({required this.version, this.buildNumber = ''});

  final String version;
  final String buildNumber;

  String get normalizedVersion {
    final trimmed = version.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.startsWith('v') || trimmed.startsWith('V')
        ? trimmed.substring(1)
        : trimmed;
  }

  String get displayVersion {
    final normalized = normalizedVersion;
    return normalized.isEmpty ? '未知版本' : 'v$normalized';
  }
}

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    this.size,
    this.sha256Digest,
  });

  final String name;
  final Uri downloadUrl;
  final int? size;
  final String? sha256Digest;

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String? ?? '').trim();
    final urlText = (json['browser_download_url'] as String? ?? '').trim();
    final uri = Uri.tryParse(urlText);
    if (name.isEmpty || uri == null || !uri.hasScheme) {
      throw const AppUpdateException('发布包信息格式无效');
    }
    final size = json['size'];
    return ReleaseAsset(
      name: name,
      downloadUrl: uri,
      sha256Digest: RegExp(r'^sha256:([a-fA-F0-9]{64})$')
          .firstMatch(json['digest'].toString())
          ?.group(1)
          ?.toLowerCase(),
      size: size is num && size >= 0 ? size.toInt() : null,
    );
  }
}

class AppRelease {
  const AppRelease({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    required this.assets,
  });

  final String tagName;
  final String version;
  final String title;
  final String notes;
  final Uri htmlUrl;
  final List<ReleaseAsset> assets;

  String get displayVersion => version.isEmpty ? tagName : 'v$version';

  ReleaseAsset? get checksumsAsset => assets
      .where((asset) => asset.name.toLowerCase() == 'sha256sums.txt')
      .firstOrNull;

  factory AppRelease.fromGitHubJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] as String? ?? '').trim();
    if (tag.isEmpty || json['draft'] == true || json['prerelease'] == true) {
      throw const AppUpdateException('无法解析最新版本号');
    }
    final normalized = tag.startsWith('v') || tag.startsWith('V')
        ? tag.substring(1)
        : tag;
    final htmlUrl =
        Uri.tryParse((json['html_url'] as String? ?? '').trim()) ??
        AppUpdateService.releasesPageUri;
    final rawAssets = json['assets'];
    final assets = <ReleaseAsset>[];
    if (rawAssets is List) {
      for (final item in rawAssets) {
        if (item is Map) {
          try {
            assets.add(ReleaseAsset.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {
            // Skip malformed asset entries rather than failing the whole check.
          }
        }
      }
    }
    final name = (json['name'] as String? ?? '').trim();
    return AppRelease(
      tagName: tag,
      version: normalized,
      title: name.isEmpty ? tag : name,
      notes: (json['body'] as String? ?? '').trim(),
      htmlUrl: htmlUrl,
      assets: assets,
    );
  }
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.latestRelease,
    required this.hasUpdate,
    required this.asset,
    required this.platform,
  });

  final AppVersionInfo currentVersion;
  final AppRelease latestRelease;
  final bool hasUpdate;
  final ReleaseAsset? asset;
  final UpdatePlatform platform;

  UpdateInstallMode get installMode {
    if (asset == null) return UpdateInstallMode.openReleasePage;
    return switch (platform) {
      UpdatePlatform.android ||
      UpdatePlatform.windows => UpdateInstallMode.directInstall,
      UpdatePlatform.ios => UpdateInstallMode.iosSigningTool,
      UpdatePlatform.macos => UpdateInstallMode.macosDiskImage,
      UpdatePlatform.linux ||
      UpdatePlatform.other => UpdateInstallMode.revealFile,
    };
  }
}

class UpdateDownloadProgress {
  const UpdateDownloadProgress({required this.receivedBytes, this.totalBytes});

  final int receivedBytes;
  final int? totalBytes;

  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }
}

class InstallActionResult {
  const InstallActionResult({
    required this.status,
    this.shouldExit = false,
    this.message,
  });

  final InstallActionStatus status;
  final bool shouldExit;
  final String? message;
}

class UpdateCancelToken {
  bool _cancelled = false;
  final List<VoidCallback> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(VoidCallback listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List<VoidCallback>.of(_listeners)) {
      listener();
    }
    _listeners.clear();
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

class AppUpdateService {
  AppUpdateService({
    MethodChannel? channel,
    HttpClient Function()? httpClientFactory,
    Future<Directory> Function()? tempDirectoryProvider,
    UpdatePlatform? platform,
    VoidCallback? onExitApp,
    Uri? latestReleaseUri,
  }) : _channel = channel ?? const MethodChannel('rengar_music/app_update'),
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _tempDirectoryProvider = tempDirectoryProvider ?? getTemporaryDirectory,
       platform = platform ?? detectPlatform(),
       _onExitApp = onExitApp ?? (() => exit(0)),
       _latestReleaseUri = latestReleaseUri ?? defaultLatestReleaseUri;

  static const githubOwner = 'RengarJS';
  static const githubRepo = 'rengar-music';
  static const githubDownloadProxyPrefix = 'https://gh-proxy.org/';

  static final Uri defaultLatestReleaseUri = Uri.https(
    'api.github.com',
    '/repos/$githubOwner/$githubRepo/releases/latest',
  );

  static final Uri releasesPageUri = Uri.https(
    'github.com',
    '/$githubOwner/$githubRepo/releases/latest',
  );

  final MethodChannel _channel;
  final HttpClient Function() _httpClientFactory;
  final Future<Directory> Function() _tempDirectoryProvider;
  final UpdatePlatform platform;
  final VoidCallback _onExitApp;
  final Uri _latestReleaseUri;

  static UpdatePlatform detectPlatform() {
    if (Platform.isAndroid) return UpdatePlatform.android;
    if (Platform.isIOS) return UpdatePlatform.ios;
    if (Platform.isMacOS) return UpdatePlatform.macos;
    if (Platform.isWindows) return UpdatePlatform.windows;
    if (Platform.isLinux) return UpdatePlatform.linux;
    return UpdatePlatform.other;
  }

  Future<AppVersionInfo> getCurrentVersion() async {
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>(
        'getAppVersion',
      );
      final version = (data?['version'] as String? ?? '').trim();
      final buildNumber = (data?['buildNumber'] as String? ?? '').trim();
      if (version.isNotEmpty) {
        return AppVersionInfo(version: version, buildNumber: buildNumber);
      }
    } on PlatformException {
      // Fall through to fallback when native metadata is unavailable.
    } on MissingPluginException {
      // Occurs in widget tests or platforms without a native handler.
    }
    return const AppVersionInfo(version: '');
  }

  Future<UpdateCheckResult> checkForUpdate({
    AppVersionInfo? currentVersion,
    bool requireKnownCurrentVersion = false,
  }) async {
    final current = currentVersion ?? await getCurrentVersion();
    final release = await fetchLatestRelease(current);
    final hasKnownCurrent = current.normalizedVersion.isNotEmpty;
    final bool hasUpdate;
    if (!hasKnownCurrent) {
      hasUpdate = !requireKnownCurrentVersion;
    } else {
      final comparison = compareSourceVersions(
        release.version,
        current.normalizedVersion,
      );
      hasUpdate = comparison != null
          ? comparison > 0
          : release.version.isNotEmpty &&
                release.version != current.normalizedVersion;
    }
    final asset = matchAsset(
      release.assets,
      platform,
      version: release.version,
    );
    return UpdateCheckResult(
      currentVersion: current,
      latestRelease: release,
      hasUpdate: hasUpdate,
      asset: asset,
      platform: platform,
    );
  }

  Future<AppRelease> fetchLatestRelease(AppVersionInfo current) async {
    try {
      return await retryRequest((attempt) => _fetchRelease(current, attempt));
    } on TimeoutException {
      throw const AppUpdateException('连接 GitHub 超时，请检查网络后重试');
    } on SocketException {
      throw const AppUpdateException('无法连接 GitHub，请检查网络后重试');
    } on HttpException {
      throw const AppUpdateException('检查更新失败，请稍后重试');
    }
  }

  Future<AppRelease> _fetchRelease(AppVersionInfo current, int attempt) async {
    final client = _httpClientFactory()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .getUrl(_latestReleaseUri)
          .timeout(const Duration(seconds: 15));
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'RengarMusic/${current.normalizedVersion.isEmpty ? 'unknown' : current.normalizedVersion}',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 400 && attempt < maxRequestAttempts) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      if (response.statusCode == 404) {
        throw const AppUpdateException('无法获取发布信息，请确认仓库已公开且存在正式版本');
      }
      if (response.statusCode == 403 &&
          response.headers.value('x-ratelimit-remaining') == '0') {
        throw const AppUpdateException('GitHub 请求过于频繁，请稍后再试');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AppUpdateException('检查更新失败（HTTP ${response.statusCode}）');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const AppUpdateException('无法解析 GitHub 版本信息');
      }
      return AppRelease.fromGitHubJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      throw const AppUpdateException('无法解析 GitHub 版本信息');
    } finally {
      client.close(force: true);
    }
  }

  static ReleaseAsset? matchAsset(
    List<ReleaseAsset> assets,
    UpdatePlatform platform, {
    required String version,
  }) {
    final packages = assets
        .where((asset) => asset.name.toLowerCase() != 'sha256sums.txt')
        .toList();
    ReleaseAsset? findFirst(bool Function(String lower) test) {
      for (final asset in packages) {
        if (test(asset.name.toLowerCase())) return asset;
      }
      return null;
    }

    return switch (platform) {
      UpdatePlatform.android =>
        packages
            .where((a) => a.name == 'RengarMusic-$version-android-arm64.apk')
            .firstOrNull,
      UpdatePlatform.ios =>
        findFirst((n) => n.endsWith('.ipa') && n.contains('ios')) ??
            findFirst((n) => n.endsWith('.ipa')),
      UpdatePlatform.macos =>
        packages
            .where((a) => a.name == 'RengarMusic-$version-macos-arm-64.dmg')
            .firstOrNull,
      UpdatePlatform.windows =>
        packages
            .where(
              (a) => a.name == 'RengarMusic-$version-windows-x64-setup.exe',
            )
            .firstOrNull,
      UpdatePlatform.linux =>
        findFirst((n) => n.endsWith('.appimage')) ??
            findFirst((n) => n.endsWith('.deb')) ??
            findFirst((n) => n.contains('linux') && n.endsWith('.tar.gz')),
      UpdatePlatform.other => null,
    };
  }

  static Map<String, String> parseSha256Sums(String content) {
    final result = <String, String>{};
    final pattern = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$');
    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = pattern.firstMatch(line);
      if (match == null) continue;
      final hash = match[1]!.toLowerCase();
      final rawName = match[2]!.trim();
      final normalized = rawName.replaceAll('\\', '/').split('/').last;
      if (normalized.isNotEmpty) {
        result[normalized] = hash;
      }
    }
    return result;
  }

  Future<String?> _fetchExpectedSha256(
    AppRelease release,
    ReleaseAsset asset,
    UpdateCancelToken? cancelToken,
  ) async {
    // Read the checksum from GitHub directly so the proxy cannot replace both
    // the installer and the value used to verify it.
    final checksumAsset = release.checksumsAsset;
    if (checksumAsset == null) return null;
    try {
      return await retryRequest((_) async {
        final client = _httpClientFactory()
          ..connectionTimeout = const Duration(seconds: 15);
        cancelToken?.addListener(() => client.close(force: true));
        try {
          final request = await client
              .getUrl(checksumAsset.downloadUrl)
              .timeout(const Duration(seconds: 15));
          request.headers.set(HttpHeaders.userAgentHeader, 'RengarMusic');
          final response = await request.close().timeout(
            const Duration(seconds: 15),
          );
          if (response.statusCode < 200 || response.statusCode >= 300) {
            throw HttpException('HTTP ${response.statusCode}');
          }
          final body = await utf8.decoder
              .bind(response)
              .join()
              .timeout(const Duration(seconds: 15));
          final sums = parseSha256Sums(body);
          return sums[asset.name];
        } finally {
          client.close(force: true);
        }
      }, cancelled: () => cancelToken?.isCancelled == true);
    } catch (_) {
      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      return null;
    }
  }

  Future<String> _sha256File(File file) async {
    final sink = _SingleDigestSink();
    final input = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return sink.value.toString().toLowerCase();
  }

  static Uri _proxyGitHubDownloadUrl(Uri originalUrl) {
    if (originalUrl.scheme != 'https' ||
        originalUrl.host.toLowerCase() != 'github.com') {
      return originalUrl;
    }
    return Uri.parse('$githubDownloadProxyPrefix$originalUrl');
  }

  Future<File> downloadUpdate(
    AppRelease release,
    ReleaseAsset asset, {
    void Function(UpdateDownloadProgress progress)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const UpdateCancelledException();
    }
    final safeName = asset.name.replaceAll('\\', '/').split('/').last;
    if (safeName.isEmpty ||
        safeName == '.' ||
        safeName == '..' ||
        safeName.contains('/')) {
      throw const AppUpdateException('更新包文件名无效');
    }

    final root = await _tempDirectoryProvider();
    final updatesDir = Directory(
      '${root.path}${Platform.pathSeparator}updates',
    );
    await updatesDir.create(recursive: true);

    final target = File('${updatesDir.path}${Platform.pathSeparator}$safeName');
    final part = File('${target.path}.part');

    final requireDigest =
        platform == UpdatePlatform.android ||
        platform == UpdatePlatform.macos ||
        platform == UpdatePlatform.windows;
    final expectedSha256 = requireDigest
        ? asset.sha256Digest
        : await _fetchExpectedSha256(release, asset, cancelToken);

    if (requireDigest && expectedSha256 == null) {
      throw const AppUpdateException('无法从 GitHub 获取校验信息，请重试或前往发布页');
    }
    if (await target.exists()) {
      final length = await target.length();
      var valid = false;
      if (expectedSha256 != null) {
        valid = await _sha256File(target) == expectedSha256;
      } else if (asset.size != null && asset.size! > 0) {
        valid = length == asset.size;
      }
      if (valid) {
        onProgress?.call(
          UpdateDownloadProgress(receivedBytes: length, totalBytes: length),
        );
        return target;
      }
      await target.delete();
    }

    // Remove older installers to avoid accumulating cached release archives.
    await for (final entity in updatesDir.list()) {
      if (entity is File &&
          entity.path != target.path &&
          entity.path != part.path) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }

    if (await part.exists()) {
      await part.delete();
    }

    final proxied = _proxyGitHubDownloadUrl(asset.downloadUrl);
    try {
      return await retryRequest((attempt) async {
        if (cancelToken?.isCancelled == true) {
          throw const UpdateCancelledException();
        }
        final client = _httpClientFactory()
          ..connectionTimeout = const Duration(seconds: 20);
        cancelToken?.addListener(() => client.close(force: true));

        IOSink? fileSink;
        try {
          final request = await client
              .getUrl(attempt == 1 ? proxied : asset.downloadUrl)
              .timeout(const Duration(seconds: 20));
          request.headers.set(HttpHeaders.userAgentHeader, 'RengarMusic');
          final response = await request.close().timeout(
            const Duration(seconds: 30),
          );
          if (response.statusCode < 200 || response.statusCode >= 300) {
            if (attempt == maxRequestAttempts) {
              throw AppUpdateException('下载更新失败（HTTP ${response.statusCode}）');
            }
            throw HttpException('HTTP ${response.statusCode}');
          }
          final totalBytes = response.contentLength > 0
              ? response.contentLength
              : asset.size;
          var receivedBytes = 0;
          onProgress?.call(
            UpdateDownloadProgress(receivedBytes: 0, totalBytes: totalBytes),
          );

          final digestSink = _SingleDigestSink();
          final hashInput = sha256.startChunkedConversion(digestSink);
          fileSink = part.openWrite();

          await for (final chunk in response.timeout(
            const Duration(seconds: 45),
          )) {
            if (cancelToken?.isCancelled == true) {
              throw const UpdateCancelledException();
            }
            fileSink.add(chunk);
            hashInput.add(chunk);
            receivedBytes += chunk.length;
            onProgress?.call(
              UpdateDownloadProgress(
                receivedBytes: receivedBytes,
                totalBytes: totalBytes,
              ),
            );
          }

          await fileSink.flush();
          await fileSink.close();
          fileSink = null;
          hashInput.close();

          if (cancelToken?.isCancelled == true) {
            throw const UpdateCancelledException();
          }
          if (receivedBytes == 0) {
            throw const AppUpdateException('下载的安装包为空，请重试');
          }
          if (expectedSha256 != null) {
            final actualHash = digestSink.value.toString().toLowerCase();
            if (actualHash != expectedSha256) {
              throw const AppUpdateException('安装包校验失败，请重新下载');
            }
          }

          if (await target.exists()) {
            await target.delete();
          }
          await part.rename(target.path);
          onProgress?.call(
            UpdateDownloadProgress(
              receivedBytes: receivedBytes,
              totalBytes: totalBytes ?? receivedBytes,
            ),
          );
          return target;
        } catch (_) {
          await _cleanupPartial(fileSink, part);
          rethrow;
        } finally {
          client.close(force: true);
        }
      }, cancelled: () => cancelToken?.isCancelled == true);
    } catch (error) {
      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      if (error is AppUpdateException) rethrow;
      if (error is TimeoutException) {
        throw const AppUpdateException('下载超时，请检查网络后重试');
      }
      if (error is SocketException) {
        throw const AppUpdateException('网络连接中断，请重试');
      }
      throw const AppUpdateException('下载更新失败，请重试');
    }
  }

  Future<void> _cleanupPartial(IOSink? sink, File part) async {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (await part.exists()) {
        await part.delete();
      }
    } catch (_) {}
  }

  Future<InstallActionResult> installUpdate(
    File file, {
    required ReleaseAsset asset,
  }) async {
    if (!await file.exists()) {
      throw const AppUpdateException('安装包不存在，请重新下载');
    }
    if (platform == UpdatePlatform.windows &&
        (asset.sha256Digest == null ||
            file.uri.pathSegments.last != asset.name ||
            await _sha256File(file) != asset.sha256Digest)) {
      throw const AppUpdateException('安装包校验失败，请重新下载');
    }
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>(
        'installUpdate',
        {
          'path': file.path,
          if (platform == UpdatePlatform.android) 'sha256': asset.sha256Digest,
        },
      );
      final statusName = data?['status'] as String? ?? 'started';
      final status = switch (statusName) {
        'permission_required' => InstallActionStatus.permissionRequired,
        'opened' => InstallActionStatus.opened,
        'chooser_opened' => InstallActionStatus.chooserOpened,
        _ => InstallActionStatus.started,
      };
      return InstallActionResult(
        status: status,
        shouldExit: data?['shouldExit'] == true,
        message: data?['message'] as String?,
      );
    } on PlatformException catch (error) {
      throw AppUpdateException(error.message ?? '无法启动安装更新');
    } on MissingPluginException {
      if (platform == UpdatePlatform.linux) {
        final result = await Process.run('xdg-open', [file.parent.path]);
        if (result.exitCode == 0) {
          return const InstallActionResult(status: InstallActionStatus.opened);
        }
      }
      throw const AppUpdateException('当前平台暂不支持自动安装，请手动安装');
    }
  }

  Future<void> revealFile(File file) async {
    if (!await file.exists()) {
      throw const AppUpdateException('安装包不存在，请重新下载');
    }
    try {
      await revealFileLocation(file, channel: _channel);
    } on PlatformException catch (error) {
      throw AppUpdateException(error.message ?? '无法打开文件位置');
    } on MissingPluginException {
      if (platform == UpdatePlatform.linux) {
        final result = await Process.run('xdg-open', [file.parent.path]);
        if (result.exitCode == 0) return;
      }
      throw const AppUpdateException('当前平台暂不支持打开文件位置');
    }
  }

  Future<void> openUrl(Uri url) async {
    if (url.scheme != 'https' && url.scheme != 'http') {
      throw const AppUpdateException('不支持的链接地址');
    }
    try {
      await _channel.invokeMethod<void>('openUrl', {'url': url.toString()});
    } on PlatformException catch (error) {
      throw AppUpdateException(error.message ?? '无法打开链接');
    } on MissingPluginException {
      if (platform == UpdatePlatform.linux) {
        final result = await Process.run('xdg-open', [url.toString()]);
        if (result.exitCode == 0) return;
      }
      throw const AppUpdateException('无法打开浏览器，请复制链接后访问');
    }
  }

  void exitApp() => _onExitApp();
}

final appUpdateServiceProvider = Provider<AppUpdateService>(
  (ref) => AppUpdateService(),
);

String formatByteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
