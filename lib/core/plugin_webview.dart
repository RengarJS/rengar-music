import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'source_download.dart';

class PluginWebView {
  HeadlessInAppWebView? _view;
  late InAppWebViewController _controller;
  bool _closed = false;

  Future<Map<String, dynamic>> open(String script, String bootstrap) async {
    await load();
    // Only the trusted shell can access the WebView bridge. Run plugin code in a worker.
    final worker =
        '''
self.onmessage = async ({data: url}) => {
try {
let {default: __plugin} = await import(url);
$bootstrap
self.onmessage = ({data}) => {
  try {
    if (data) eval(data);
    const poll = () => {
      try {
        const value = __poll();
        if (value === '{}') setTimeout(poll, 5);
        else postMessage(value);
      } catch (_) { postMessage(null); }
    };
    setTimeout(poll, 0);
  } catch (_) { postMessage(null); }
};
self.onmessage({data:null});
} catch (_) { postMessage(null); }
};
''';
    return _step('''
const blob = text => URL.createObjectURL(new Blob([text], {type:'text/javascript'}));
const url = 'data:text/javascript;base64,${base64Encode(utf8.encode(script))}';
globalThis.worker = new Worker(blob(${jsonEncode(worker)}));
globalThis.reply = undefined;
worker.onerror = () => { reply = null; };
worker.onmessage = ({data}) => {
  reply = typeof data === 'string' && new TextEncoder().encode(data).length <= $maxSourceBytes ? data : null;
};
worker.postMessage(url);
''');
  }

  static const html = '''
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src blob: data: 'unsafe-eval'; worker-src blob:; connect-src 'none'">
<title>Rengar</title>''';

  Future<void> load() async {
    final ready = Completer<InAppWebViewController>();
    final view = _view = HeadlessInAppWebView(
      initialSettings: InAppWebViewSettings(
        allowFileAccess: false,
        allowContentAccess: false,
        javaScriptCanOpenWindowsAutomatically: false,
      ),
      initialData: InAppWebViewInitialData(data: html),
      onLoadStop: (controller, _) {
        if (!ready.isCompleted) ready.complete(controller);
      },
    );
    await view.run().timeout(const Duration(seconds: 5));
    _controller = await ready.future.timeout(const Duration(seconds: 5));
  }

  Future<dynamic> evaluate(String source) =>
      _controller.evaluateJavascript(source: source);

  Future<Map<String, dynamic>> eval(String command) =>
      _step('reply = undefined; worker.postMessage(${jsonEncode(command)});');

  Future<Map<String, dynamic>> _step(String command) => _read(command).timeout(
    const Duration(seconds: 5),
    onTimeout: () => throw const FormatException('WebView 插件执行超时'),
  );

  Future<Map<String, dynamic>> _read(String command) async {
    await evaluate(command);
    while (!_closed) {
      final value = await evaluate('reply === undefined ? "" : reply');
      if (value != '') {
        if (value is String) {
          final data = jsonDecode(value);
          if (data is Map<String, dynamic>) return data;
        }
        throw const FormatException('WebView 插件执行失败或返回值过大');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw const FormatException('WebView 已关闭');
  }

  Future<void> close() async {
    _closed = true;
    await _view?.dispose();
  }
}
