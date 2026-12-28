import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:puppeteer/puppeteer.dart';
import 'package:rengar_music/core/plugin_webview.dart';

void useBrowserPlugins() {
  late Browser browser;
  setUpAll(() async {
    browser = await puppeteer.launch(
      executablePath:
          Platform.environment['CHROME_EXECUTABLE'] ??
          (Platform.isMacOS
              ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
              : Platform.isWindows
              ? r'C:\Program Files\Google\Chrome\Application\chrome.exe'
              : 'google-chrome'),
    );
    PluginWebView.setDefaultHostForTesting(_TestHost(browser));
  });
  tearDownAll(() async {
    await PluginWebView.disposeDefaultHost();
    await browser.close();
  });
}

class _TestHost extends PluginWebViewHost {
  _TestHost(this.browser);
  final Browser browser;
  Page? _page;

  @override
  Future<void> load() async {
    final page = _page = await browser.newPage();
    await page.exposeFunction(
      '__rengarReply',
      (num id, Object? payload) => deliverReply(id.toInt(), payload),
    );
    await page.setContent(PluginWebViewHost.html);
  }

  @override
  Future<dynamic> evaluate(String source) {
    final page = _page;
    if (page == null) throw const FormatException('WebView 宿主未就绪');
    return page.evaluate('() => (0,eval)(${jsonEncode(source)})');
  }

  @override
  Future<void> disposeBackend() async {
    final page = _page;
    _page = null;
    if (page != null && !page.isClosed) {
      await page.close();
    }
  }
}
