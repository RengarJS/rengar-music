import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/core/plugin_webview.dart';

class _DelayedHost extends PluginWebViewHost {
  final started = Completer<void>();
  final evaluated = Completer<void>();

  @override
  Future<void> load() async {}

  @override
  Future<dynamic> evaluate(String source) async {
    if (source.startsWith('globalThis.__rengarHost.open(')) {
      started.complete();
      await evaluated.future;
    }
    return true;
  }
}

void main() {
  test('命令执行期间取消只向调用方报告一次关闭错误', () async {
    final host = _DelayedHost();
    final view = PluginWebView(host);
    final cancel = Completer<void>();
    final result = expectLater(
      view.open('', '', cancelled: cancel.future),
      throwsFormatException,
    );
    await host.started.future;
    cancel.complete();
    await Future<void>.delayed(Duration.zero);
    host.evaluated.complete();
    await result;
  });
}
