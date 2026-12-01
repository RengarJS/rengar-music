import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/ceru_runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class MemoryFile extends PlatformFile {
  MemoryFile(String content) : bytes = Uint8List.fromList(utf8.encode(content));
  final Uint8List bytes;
  @override
  String get name => 'source.js';
  @override
  Uri get uri => Uri.file('/source.js');
  @override
  get xFile => throw UnimplementedError();
  @override
  int lengthSync() => bytes.length;
  @override
  Future<int> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class TestPicker extends FilePickerPlatform {
  PlatformFile? file;
  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file;
}

class UpdateTestRuntime extends CeruRuntime {
  Map<String, dynamic> result = {
    'update': null,
    'requested': true,
    'failed': false,
  };
  String downloadedScript = '';
  String? downloadedUrl;
  @override
  Future<Map<String, dynamic>> checkUpdate({required String script}) async =>
      result;
  @override
  Future<List<int>> downloadUpdate(String url) async {
    downloadedUrl = url;
    return utf8.encode(downloadedScript);
  }
}

const validPlugin = '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"测试音源","version":"1.0.0","provides":{"providers":[{"id":"test","name":"测试平台","protocols":["music.search@1","music.resolve@1"],"qualities":["128k","flac"]}]}};
exports.activate = async ctx => {};
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('新音源校验后直接导入，取消选择或无效文件不会导入', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-import-');
    addTearDown(() => dir.delete(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final oldPicker = FilePickerPlatform.instance;
    final picker = TestPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = oldPicker);
    final music = MusicController();
    await music.initialize();
    addTearDown(music.dispose);
    Future<bool> unexpected(MusicSource _, _, bool _) async =>
        throw StateError('unexpected confirmation');
    expect(
      await music.importSource(confirmReplacement: unexpected),
      SourceImportResult.cancelled,
    );
    picker.file = MemoryFile('不合法的内容');
    await expectLater(
      music.importSource(confirmReplacement: unexpected),
      throwsFormatException,
    );
    expect(music.sources, isEmpty);
    picker.file = MemoryFile(validPlugin);
    expect(
      await music.importSource(confirmReplacement: unexpected),
      SourceImportResult.imported,
    );
    expect(music.sources.single.name, '测试音源');
    expect(
      music.qualityForPlatform(
        music.sources.single,
        music.sources.single.platforms.single,
      ),
      'flac',
    );
    expect(
      await File('${dir.path}/sources/${music.sources.single.id}.js')
          .readAsString(),
      validPlugin,
    );
    expect(
      await music.importSource(confirmReplacement: unexpected),
      SourceImportResult.sameVersion,
    );
  });
  test('导入重复音源时按版本替换，并保留选择和有效音质', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-reimport-');
    addTearDown(() => dir.delete(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final oldPicker = FilePickerPlatform.instance;
    final picker = TestPicker()..file = MemoryFile(validPlugin);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = oldPicker);
    final music = MusicController();
    await music.initialize();
    addTearDown(music.dispose);
    expect(
      await music.importSource(confirmReplacement: (_, _, _) async => true),
      SourceImportResult.imported,
    );
    final original = music.sources.single;
    await music.selectPlatformQuality(
      original,
      original.platforms.single,
      'flac',
    );
    final file = File('${dir.path}/sources/${original.id}.js');
    var prompts = 0;
    Future<bool> confirmOld(MusicSource source, manifest, bool isLower) async {
      prompts++;
      expect(source.id, original.id);
      expect(isLower, isTrue);
      return false;
    }

    final newer = validPlugin
        .replaceFirst('1.0.0', '1.10.0')
        .replaceFirst('"id":"test","name":"测试平台"', '"id":"new","name":"新平台"');
    picker.file = MemoryFile(newer);
    expect(
      await music.importSource(confirmReplacement: confirmOld),
      SourceImportResult.replaced,
    );
    expect(prompts, 0);
    expect(music.sources.single.id, original.id);
    expect(music.selectedSource?.id, original.id);
    expect(
      music.qualityForPlatform(
        music.sources.single,
        music.sources.single.platforms.single,
      ),
      'flac',
    );
    expect(music.searchProviders.single.id, 'new');
    expect(await file.readAsString(), newer);
    picker.file = MemoryFile(validPlugin);
    expect(
      await music.importSource(confirmReplacement: confirmOld),
      SourceImportResult.cancelled,
    );
    expect(prompts, 1);
    expect(await file.readAsString(), newer);
    expect(
      await music.importSource(
        confirmReplacement: (_, _, isLower) async {
          expect(isLower, isTrue);
          return true;
        },
      ),
      SourceImportResult.replaced,
    );
    expect(await file.readAsString(), validPlugin);
    picker.file = MemoryFile(validPlugin.replaceFirst('1.0.0', 'custom'));
    expect(
      await music.importSource(
        confirmReplacement: (_, _, isLower) async {
          expect(isLower, isFalse);
          return false;
        },
      ),
      SourceImportResult.cancelled,
    );
    expect(await file.readAsString(), validPlugin);
    picker.file = MemoryFile(validPlugin.replaceFirst('1.0.0', 'v1.0'));
    expect(
      await music.importSource(
        confirmReplacement: (_, _, _) async => throw StateError('unexpected'),
      ),
      SourceImportResult.sameVersion,
    );
    final restored = MusicController();
    await restored.initialize();
    expect(restored.sources.single.version, '1.0.0');
    expect(
      restored.qualityForPlatform(
        restored.sources.single,
        restored.sources.single.platforms.single,
      ),
      'flac',
    );
    restored.dispose();
  });

  test('版本比较按数值和预发布版本排序', () {
    expect(compareSourceVersions('v1.10', '1.9.9'), greaterThan(0));
    expect(compareSourceVersions('1.0.0-beta.2', '1.0.0-beta.11'), lessThan(0));
    expect(compareSourceVersions('1.0.0', '1.0.0-rc.1'), greaterThan(0));
    expect(compareSourceVersions('1.0+1', '1.0.0+2'), 0);
    expect(compareSourceVersions('custom', '1.0'), isNull);
  });
  test('在线更新使用插件提供的地址，校验版本和身份并保留当前设置', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('rengar-online-update-');
    addTearDown(() => dir.delete(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final oldPicker = FilePickerPlatform.instance;
    final picker = TestPicker()..file = MemoryFile(validPlugin);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = oldPicker);
    final runtime = UpdateTestRuntime();
    final music = MusicController(runtime: runtime);
    await music.initialize();
    addTearDown(music.dispose);
    await music.importSource(confirmReplacement: (_, _, _) async => true);
    final original = music.sources.single;
    await music.selectPlatformQuality(
      original,
      original.platforms.single,
      'flac',
    );
    final file = File('${dir.path}/sources/${original.id}.js');
    expect(
      await music.updateSource(original, confirm: (_) async => true),
      SourceUpdateResult.upToDate,
    );
    expect(runtime.downloadedUrl, isNull);
    runtime.result = {
      'update': {'url': 'https://example.com/update.js', 'version': '2.0'},
      'requested': true,
      'failed': false,
    };
    runtime.downloadedScript = validPlugin.replaceFirst(
      '"version":"1.0.0"',
      '"version":"2.0"',
    );
    expect(
      await music.updateSource(original, confirm: (_) async => false),
      SourceUpdateResult.cancelled,
    );
    expect(await file.readAsString(), validPlugin);
    runtime.downloadedScript = runtime.downloadedScript.replaceFirst(
      'test.plugin',
      'other.plugin',
    );
    await expectLater(
      music.updateSource(original, confirm: (_) async => true),
      throwsFormatException,
    );
    expect(await file.readAsString(), validPlugin);
    runtime.downloadedScript = runtime.downloadedScript.replaceFirst(
      'other.plugin',
      'test.plugin',
    );
    expect(
      await music.updateSource(original, confirm: (_) async => true),
      SourceUpdateResult.updated,
    );
    expect(runtime.downloadedUrl, 'https://example.com/update.js');
    expect(music.sources.single.version, '2.0');
    expect(music.selectedSource?.id, original.id);
    expect(
      music.qualityForPlatform(
        music.sources.single,
        music.sources.single.platforms.single,
      ),
      'flac',
    );
    expect(await file.readAsString(), runtime.downloadedScript);
    runtime.result = {'update': null, 'requested': false, 'failed': false};
    await expectLater(
      music.updateSource(music.sources.single, confirm: (_) async => true),
      throwsFormatException,
    );
    runtime.result = {'update': null, 'requested': true, 'failed': true};
    await expectLater(
      music.updateSource(music.sources.single, confirm: (_) async => true),
      throwsFormatException,
    );
  });
}
