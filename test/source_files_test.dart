import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/source_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('rengar_music/source_files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('冷启动读取路径，跳过无效文件，依次处理后续请求', () async {
    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final file = await File('${directory.path}/音 源.JS').writeAsBytes([1]);
    final items = <Object>[
      file.path,
      'bad.txt',
      Uint8List.fromList([2]),
    ];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'take');
      return items.isEmpty ? null : items.removeAt(0);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final received = <int>[];
    final errors = <String>[];
    final files = SourceFiles(
      busy: () => false,
      onFile: (bytes) async => received.add(bytes.single),
      onError: errors.add,
    );
    addTearDown(files.dispose);
    await files.start();
    expect(received, [1, 2]);
    expect(errors, hasLength(1));
  });

  test('导入确认期间再次拖入插件，等待前一个完成后依次处理', () async {
    final items = [1];
    messenger.setMockMethodCallHandler(channel, (_) async {
      return items.isEmpty ? null : Uint8List.fromList([items.removeAt(0)]);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final received = <int>[];
    final confirming = Completer<void>();
    final confirmed = Completer<void>();
    final files = SourceFiles(
      busy: () => false,
      onFile: (bytes) async {
        received.add(bytes.single);
        if (received.length == 1) {
          confirming.complete();
          await confirmed.future;
        }
      },
      onError: fail,
    );
    addTearDown(files.dispose);
    final reading = files.start();
    await confirming.future;
    items.addAll([2, 3]);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('available')),
      (_) {},
    );
    expect(received, [1]);
    confirmed.complete();
    await reading;
    expect(received, [1, 2, 3]);
  });

  test('运行中打开文件，读取期间遇到手动导入时等待且只处理一次', () async {
    var busy = false;
    var calls = 0;
    final reading = Completer<void>();
    final result = Completer<Uint8List>();
    messenger.setMockMethodCallHandler(channel, (_) async {
      if (++calls != 2) return null;
      reading.complete();
      return result.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final received = <int>[];
    final files = SourceFiles(
      busy: () => busy,
      onFile: (bytes) async => received.add(bytes.single),
      onError: fail,
    );
    addTearDown(files.dispose);
    await files.start();
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('available')),
      (_) {},
    );
    await reading.future;
    busy = true;
    result.complete(Uint8List.fromList([7]));
    await Future<void>.delayed(Duration.zero);
    expect(received, isEmpty);
    busy = false;
    await files.resume();
    await files.resume();
    expect(received, [7]);
  });
}
