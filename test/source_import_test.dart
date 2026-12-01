import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/music.dart';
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

const validPlugin = '''
exports.manifest = {"manifestVersion":3,"engines":{"logicRuntime":"ceru-js@1"},"id":"test.plugin","name":"测试音源","provides":{"providers":[{"id":"test","name":"测试平台","protocols":["music.search@1","music.resolve@1"],"qualities":["128k","flac"]}]}};
exports.activate = async ctx => {};
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('先校验，确认后才写入；取消或文件无效不会导入', () async {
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

    var confirmations = 0;
    picker.file = MemoryFile('不合法的内容');
    await expectLater(
      music.importSource(
        confirm: (_) async {
          confirmations++;
          return true;
        },
      ),
      throwsFormatException,
    );
    expect(confirmations, 0);
    expect(music.sources, isEmpty);
    expect(await Directory('${dir.path}/sources').exists(), isFalse);

    picker.file = MemoryFile(validPlugin);
    await music.importSource(
      confirm: (manifest) async {
        confirmations++;
        expect(manifest.name, '测试音源');
        expect(await Directory('${dir.path}/sources').exists(), isFalse);
        return false;
      },
    );
    expect(confirmations, 1);
    expect(music.sources, isEmpty);
    expect(await Directory('${dir.path}/sources').exists(), isFalse);

    await music.importSource(
      confirm: (_) async {
        confirmations++;
        return true;
      },
    );
    expect(confirmations, 2);
    expect(music.sources.single.name, '测试音源');
    expect(music.qualityForSource(music.sources.single), '128k');
    expect(
      await File('${dir.path}/sources/${music.sources.single.id}.js')
          .readAsString(),
      validPlugin,
    );
    await expectLater(
      music.importSource(
        confirm: (_) async {
          confirmations++;
          return true;
        },
      ),
      throwsFormatException,
    );
    expect(confirmations, 2);
  });
}
