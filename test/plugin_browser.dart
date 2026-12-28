import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:puppeteer/puppeteer.dart';
import 'package:rengar_music/core/plugin_engine.dart';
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
    PluginEngine.createWebView = () => _TestView(browser);
  });
  tearDownAll(() => browser.close());
}

class _TestView extends PluginWebView {
  _TestView(this.browser);
  final Browser browser;
  late Page page;

  @override
  Future<void> load() async {
    page = await browser.newPage();
    await page.setContent(PluginWebView.html);
  }

  @override
  Future<dynamic> evaluate(String source) =>
      page.evaluate('() => (0,eval)(${jsonEncode(source)})');

  @override
  Future<void> close() async {
    await super.close();
    await page.close();
  }
}
