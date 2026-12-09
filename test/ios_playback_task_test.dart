import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/ios_playback_task.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/playback_task');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('切歌开始前申请后台时间，结束后释放', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add('${call.method}:${call.arguments}');
      return call.method == 'begin' ? 7 : null;
    });
    const task = IosPlaybackTask(enabled: true, channel: channel);
    final pending = Completer<void>();
    final running = task.run(() async {
      calls.add('switch');
      await pending.future;
    });
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['begin:null', 'switch']);
    pending.complete();
    await running;
    expect(calls, ['begin:null', 'switch', 'end:7']);
  });

  test('切歌出错时仍释放后台任务', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'begin' ? 3 : null;
    });
    const task = IosPlaybackTask(enabled: true, channel: channel);
    await expectLater(
      task.run<void>(() async => throw StateError('failure')),
      throwsStateError,
    );
    expect(calls, ['begin', 'end']);
  });

  test('后台任务不可用时仍可切歌', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    const task = IosPlaybackTask(enabled: true, channel: channel);
    expect(await task.run(() async => 42), 42);
  });
}
