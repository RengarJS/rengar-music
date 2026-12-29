import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'source_download.dart';

String _jsLiteral(Object? value) => jsonEncode(
  value,
).replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');

/// Shared headless WebView host that runs isolated plugin Workers on demand.
class PluginWebViewHost {
  PluginWebViewHost({this.maxConcurrentWorkers = defaultMaxConcurrentWorkers});

  static const int defaultMaxConcurrentWorkers = 6;

  static const html = '''
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src blob: data: 'unsafe-eval'; worker-src blob:; connect-src 'none'">
<title>Rengar</title>''';

  static final String _hostScript =
      '''
(() => {
  if (!globalThis.__rengarHost) {
    const workers = new Map();
    const templates = new Map();
    const encoder = new TextEncoder();
    const sendReply = (id, data) => {
      const payload = typeof data === 'string' && encoder.encode(data).length <= $maxSourceBytes ? data : null;
      if (typeof window !== 'undefined' && window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function') {
        try {
          const p = window.flutter_inappwebview.callHandler('__rengarReply', id, payload);
          if (p && typeof p.catch === 'function') p.catch(() => {});
          return;
        } catch (_) {}
      }
      if (typeof globalThis.__rengarReply === 'function') {
        try {
          globalThis.__rengarReply(id, payload);
          return;
        } catch (_) {}
      }
      const entry = workers.get(id);
      if (entry) entry.reply = payload;
    };
    const templateUrl = source => {
      let url = templates.get(source);
      if (!url) {
        url = URL.createObjectURL(new Blob([source], { type: 'text/javascript' }));
        templates.set(source, url);
      }
      return url;
    };
    globalThis.__rengarHost = {
      hasBridge() {
        return (typeof window !== 'undefined' && !!window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function')
          || typeof globalThis.__rengarReply === 'function';
      },
      open(id, workerSource, script) {
        const worker = new Worker(templateUrl(workerSource));
        const entry = { worker, reply: undefined };
        workers.set(id, entry);
        worker.onerror = () => sendReply(id, null);
        worker.onmessage = ({ data }) => sendReply(id, data);
        worker.postMessage(script);
      },
      send(id, message) {
        const entry = workers.get(id);
        if (!entry) return false;
        entry.reply = undefined;
        entry.worker.postMessage(message);
        return true;
      },
      take(id) {
        const entry = workers.get(id);
        if (!entry) return null;
        if (entry.reply === undefined) return '';
        const value = entry.reply;
        entry.reply = undefined;
        return value;
      },
      close(id) {
        const entry = workers.get(id);
        if (!entry) return;
        workers.delete(id);
        try { entry.worker.terminate(); } catch (_) {}
      },
      disposeAll() {
        for (const entry of workers.values()) {
          try { entry.worker.terminate(); } catch (_) {}
        }
        workers.clear();
        for (const url of templates.values()) {
          try { URL.revokeObjectURL(url); } catch (_) {}
        }
        templates.clear();
      }
    };
  }
  return globalThis.__rengarHost.hasBridge();
})()
''';

  final int maxConcurrentWorkers;

  HeadlessInAppWebView? _view;
  InAppWebViewController? _controller;
  Future<void>? _initializing;
  bool _ready = false;
  bool _hasBridge = false;
  int _generation = 0;
  int _nextWorkerId = 1;
  int _activeWorkers = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  final Map<int, Completer<Object?>> _pendingReplies = {};

  bool get hasBridge => _hasBridge;

  /// Pre-initializes the shared headless WebView host in the background so the
  /// first plugin call (e.g. discovery on home) does not pay cold-start cost.
  void warmup() {
    if (_ready || _initializing != null) return;
    unawaited(_ensureReady().catchError((Object _) {}));
  }

  Future<void> load() async {
    final ready = Completer<InAppWebViewController>();
    final generation = _generation;
    void handleProcessLost(InAppWebViewController _) {
      if (_generation == generation) {
        unawaited(reset());
      }
    }

    final view = _view = HeadlessInAppWebView(
      initialSettings: InAppWebViewSettings(
        allowFileAccess: false,
        allowContentAccess: false,
        javaScriptCanOpenWindowsAutomatically: false,
      ),
      initialData: InAppWebViewInitialData(data: html),
      onWebViewCreated: (controller) {
        controller.addJavaScriptHandler(
          handlerName: '__rengarReply',
          callback: (args) {
            if (args.isNotEmpty && args[0] is num) {
              deliverReply((args[0] as num).toInt(), args.length > 1 ? args[1] : null);
            }
          },
        );
      },
      onLoadStop: (controller, _) {
        if (!ready.isCompleted) ready.complete(controller);
      },
      onWebContentProcessDidTerminate: handleProcessLost,
      onRenderProcessGone: (controller, _) => handleProcessLost(controller),
    );
    await view.run().timeout(const Duration(seconds: 10));
    _controller = await ready.future.timeout(const Duration(seconds: 10));
  }

  Future<dynamic> evaluate(String source) {
    final controller = _controller;
    if (controller == null) {
      throw const FormatException('WebView 宿主未就绪');
    }
    return controller.evaluateJavascript(source: source);
  }

  Future<void> disposeBackend() async {
    final view = _view;
    _view = null;
    _controller = null;
    if (view != null) {
      try {
        await view.dispose();
      } catch (_) {}
    }
  }

  void deliverReply(int workerId, Object? payload) {
    final pending = _pendingReplies.remove(workerId);
    if (pending != null && !pending.isCompleted) {
      pending.complete(payload);
    }
  }

  Future<void> _ensureReady() {
    if (_ready) return Future.value();
    return _initializing ??= _init();
  }

  Future<void> _init() async {
    final generation = _generation;
    try {
      await load();
      final bridged = await evaluate(_hostScript);
      if (_generation != generation) {
        throw const FormatException('WebView 宿主已重置');
      }
      _hasBridge = bridged == true;
      _ready = true;
    } catch (_) {
      if (_generation == generation) {
        await _resetInternal();
      }
      rethrow;
    } finally {
      if (_generation == generation) {
        _initializing = null;
      }
    }
  }

  Future<void> _acquireSlot([Future<void>? cancelled]) async {
    if (_activeWorkers < maxConcurrentWorkers) {
      _activeWorkers++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.addLast(waiter);
    if (cancelled != null) {
      unawaited(
        cancelled.then((_) {
          if (!waiter.isCompleted) {
            _waiters.remove(waiter);
            waiter.completeError(const FormatException('WebView 已关闭'));
          }
        }),
      );
    }
    await waiter.future;
  }

  void _releaseSlot() {
    while (_waiters.isNotEmpty) {
      final next = _waiters.removeFirst();
      if (!next.isCompleted) {
        next.complete();
        return;
      }
    }
    if (_activeWorkers > 0) _activeWorkers--;
  }

  Future<void> reset() => _resetInternal();

  Future<void> _resetInternal() async {
    _generation++;
    _ready = false;
    _hasBridge = false;
    _initializing = null;
    for (final listener in List<void Function()>.of(PluginWebView._resetListeners)) {
      try {
        listener();
      } catch (_) {}
    }
    final pending = _pendingReplies.values.toList();
    _pendingReplies.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(const FormatException('WebView 宿主已重置'));
      }
    }
    if (_controller != null) {
      try {
        await evaluate('globalThis.__rengarHost?.disposeAll()');
      } catch (_) {}
    }
    await disposeBackend();
  }

  Future<void> dispose() => _resetInternal();

  int _allocateWorkerId() => _nextWorkerId++;
}

/// A single isolated Web Worker session running inside a shared [PluginWebViewHost].
class PluginWebView {
  PluginWebView([PluginWebViewHost? host]) : _host = host ?? defaultHost;

  static PluginWebViewHost? _defaultHost;

  static PluginWebViewHost get defaultHost =>
      _defaultHost ??= PluginWebViewHost();

  static final List<void Function()> _resetListeners = [];

  static void addHostResetListener(void Function() listener) {
    if (!_resetListeners.contains(listener)) {
      _resetListeners.add(listener);
    }
  }

  @visibleForTesting
  static void setDefaultHostForTesting(PluginWebViewHost? host) {
    _defaultHost = host;
  }

  @visibleForTesting
  static Future<void> disposeDefaultHost() async {
    for (final listener in List<void Function()>.of(_resetListeners)) {
      try {
        listener();
      } catch (_) {}
    }
    final host = _defaultHost;
    _defaultHost = null;
    if (host != null) {
      await host.dispose();
    }
  }

  static const html = PluginWebViewHost.html;

  final PluginWebViewHost _host;
  int? _workerId;
  int? _hostGeneration;
  bool _hasSlot = false;
  bool _closed = false;

  bool get isAlive =>
      !_closed &&
      _workerId != null &&
      _host._ready &&
      _hostGeneration == _host._generation;

  Future<Map<String, dynamic>> open(
    String script,
    String workerSource, {
    Future<void>? cancelled,
  }) async {
    if (_closed) throw const FormatException('WebView 已关闭');
    await _host._acquireSlot(cancelled);
    _hasSlot = true;
    try {
      if (_closed) throw const FormatException('WebView 已关闭');
      await _host._ensureReady();
      if (_closed) throw const FormatException('WebView 已关闭');
      final id = _workerId = _host._allocateWorkerId();
      _hostGeneration = _host._generation;
      return await _step(
        'globalThis.__rengarHost.open($id, ${_jsLiteral(workerSource)}, ${_jsLiteral(script)})',
        cancelled: cancelled,
      );
    } catch (_) {
      await close();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> send(
    Map<String, dynamic> message, {
    Future<void>? cancelled,
  }) {
    final id = _workerId;
    if (_closed || id == null || _hostGeneration != _host._generation) {
      throw const FormatException('WebView 已关闭');
    }
    return _step(
      'globalThis.__rengarHost.send($id, ${_jsLiteral(message)})',
      cancelled: cancelled,
    );
  }

  Future<Map<String, dynamic>> _step(
    String command, {
    Future<void>? cancelled,
  }) async {
    final id = _workerId;
    if (_closed || id == null) throw const FormatException('WebView 已关闭');
    final future = _host.hasBridge
        ? _readEventDriven(id, command, cancelled)
        : _readPolling(id, command, cancelled);
    return future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        _host._pendingReplies.remove(id);
        throw const FormatException('WebView 插件执行超时');
      },
    );
  }

  Future<Map<String, dynamic>> _readEventDriven(
    int id,
    String command,
    Future<void>? cancelled,
  ) async {
    final reply = Completer<Object?>();
    // Cancellation can fail the reply before evaluate returns. The await below still propagates it.
    reply.future.ignore();
    var done = false;
    _host._pendingReplies[id] = reply;
    if (cancelled != null) {
      unawaited(
        cancelled.then((_) {
          if (!done && !reply.isCompleted) {
            _host._pendingReplies.remove(id);
            reply.completeError(const FormatException('WebView 已关闭'));
          }
        }),
      );
    }
    var evaluated = false;
    try {
      await _host.evaluate(command);
      evaluated = true;
      final value = await reply.future;
      return _decodeReply(value);
    } catch (_) {
      _host._pendingReplies.remove(id);
      if (!evaluated && !_closed && _hostGeneration == _host._generation) {
        unawaited(_host.reset());
      }
      rethrow;
    } finally {
      done = true;
    }
  }

  Future<Map<String, dynamic>> _readPolling(
    int id,
    String command,
    Future<void>? cancelled,
  ) async {
    var aborted = false;
    if (cancelled != null) {
      unawaited(cancelled.then((_) => aborted = true));
    }
    try {
      await _host.evaluate(command);
    } catch (_) {
      if (!_closed && _hostGeneration == _host._generation) {
        unawaited(_host.reset());
      }
      rethrow;
    }
    while (!_closed && !aborted && _hostGeneration == _host._generation) {
      final value = await _host.evaluate('globalThis.__rengarHost.take($id)');
      if (value != '') {
        return _decodeReply(value);
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw const FormatException('WebView 已关闭');
  }

  Map<String, dynamic> _decodeReply(Object? value) {
    if (value is String) {
      final data = jsonDecode(value);
      if (data is Map<String, dynamic>) return data;
    }
    throw const FormatException('WebView 插件执行失败或返回值过大');
  }

  void _releaseSlotIfHeld() {
    if (_hasSlot) {
      _hasSlot = false;
      _host._releaseSlot();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final id = _workerId;
    _workerId = null;
    if (id != null) {
      final pending = _host._pendingReplies.remove(id);
      if (pending != null && !pending.isCompleted) {
        pending.completeError(const FormatException('WebView 已关闭'));
      }
      if (_host._ready && _hostGeneration == _host._generation) {
        try {
          await _host.evaluate('globalThis.__rengarHost?.close($id)');
        } catch (_) {}
      }
    }
    _releaseSlotIfHeld();
  }
}
