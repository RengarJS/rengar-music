import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

@Native<Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>)>(
  symbol: 'rengar_js_open',
)
external Pointer<Void> _open(
  Pointer<Utf8> shim,
  Pointer<Utf8> script,
  Pointer<Utf8> host,
);

@Native<Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>)>(
  symbol: 'rengar_js_step',
)
external Pointer<Utf8> _step(Pointer<Void> worker, Pointer<Utf8> message);

@Native<Void Function(Pointer<Void>)>(symbol: 'rengar_js_close')
external void _close(Pointer<Void> worker);

// Each isolate owns its VM, including destruction after cancellation. Killing
// an isolate inside an FFI call could skip the finally block and leak the VM.
Future<void> _runWorker(SendPort owner) async {
  final commands = ReceivePort();
  owner.send(commands.sendPort);
  Pointer<Void> vm = nullptr;
  Timer? timer;
  void pump([String? data]) {
    final result = using(
      (arena) => _step(vm, data?.toNativeUtf8(allocator: arena) ?? nullptr),
    );
    if (result == nullptr) {
      owner.send(false);
      commands.close();
      return;
    }
    final text = result.toDartString();
    final wait = int.tryParse(text);
    if (wait == null) {
      owner.send(text);
    } else {
      timer = Timer(Duration(milliseconds: wait.clamp(0, 100)), pump);
    }
  }

  try {
    await for (final command in commands) {
      if (command == null) break;
      if (command is List<String>) {
        vm = using(
          (arena) => _open(
            command[0].toNativeUtf8(allocator: arena),
            command[1].toNativeUtf8(allocator: arena),
            command[2].toNativeUtf8(allocator: arena),
          ),
        );
        if (vm == nullptr) {
          owner.send(false);
          break;
        }
        pump();
      } else {
        pump(command as String);
      }
    }
  } finally {
    timer?.cancel();
    commands.close();
    if (vm != nullptr) _close(vm);
  }
}

class PluginWorker {
  static final _shim = Future.wait([
    rootBundle.loadString('assets/runtime/web.js'),
    rootBundle.loadString('assets/runtime/host.js'),
  ]).then((parts) => parts.join('\n'));
  static final _waiters = Queue<Completer<void>>();
  static bool get hasWaiters => _waiters.isNotEmpty;
  static int _active = 0;
  static const _closedError = FormatException('插件已关闭');
  static const _failed = FormatException('插件执行失败或返回值过大');

  final _events = ReceivePort();
  final _ready = Completer<SendPort>();
  Completer<void>? _waiting;
  Completer<String>? _pending;
  SendPort? _commands;
  bool _closed = false;
  bool _slot = false;

  bool get isAlive => !_closed && _commands != null;

  Future<void> _acquire() async {
    if (_active < 6) {
      _active++;
    } else {
      final waiter = _waiting = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
      _waiting = null;
    }
    _slot = true;
    if (_closed) {
      _release();
      throw _closedError;
    }
  }

  void _release() {
    if (!_slot) return;
    _slot = false;
    if (_waiters.isEmpty) {
      _active--;
    } else {
      _waiters.removeFirst().complete();
    }
  }

  Future<Map<String, dynamic>> open(
    String script,
    String workerSource, {
    Future<void>? cancelled,
  }) async {
    if (_closed) throw _closedError;
    var opening = true;
    try {
      if (cancelled != null) {
        unawaited(
          cancelled.then((_) {
            if (opening) unawaited(close());
          }),
        );
      }
      await _acquire();
      if (_closed) throw _closedError;
      final shim = await _shim;
      if (_closed) throw _closedError;
      final port = _events.sendPort;
      _events.listen((value) {
        if (value is SendPort) {
          _ready.complete(value);
        } else if (value == null) {
          _events.close();
          _release();
          if (!_ready.isCompleted) _ready.completeError(_failed);
          _closed = true;
          _fail(_failed);
        } else if (value is String) {
          final pending = _pending;
          if (pending != null && !pending.isCompleted) pending.complete(value);
        } else {
          _fail(_failed);
        }
      });
      _starting = true;
      try {
        await Isolate.spawn(
          _runWorker,
          port,
          onExit: port,
          onError: port,
          debugName: 'plugin',
        );
      } catch (_) {
        _starting = false;
        rethrow;
      }
      _commands = await _ready.future;
      if (_closed) _commands!.send(null);
      if (_closed) throw _closedError;
      return await _request([shim, script, workerSource]);
    } catch (_) {
      await close();
      rethrow;
    } finally {
      opening = false;
    }
  }

  bool _starting = false;

  Future<Map<String, dynamic>> send(
    Map<String, dynamic> message, {
    Future<void>? cancelled,
  }) => _request(jsonEncode(message), cancelled: cancelled);

  Future<Map<String, dynamic>> _request(
    Object input, {
    Future<void>? cancelled,
  }) async {
    if (!isAlive) throw _closedError;
    if (_pending != null) throw StateError('插件正在执行');
    final reply = _pending = Completer<String>();
    if (cancelled != null) {
      unawaited(
        cancelled.then((_) {
          if (identical(_pending, reply)) unawaited(close());
        }),
      );
    }
    try {
      _commands!.send(input);
      final text = await reply.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw const FormatException('插件执行超时'),
      );
      final result = jsonDecode(text);
      if (result is! Map<String, dynamic>) throw _failed;
      return result;
    } catch (_) {
      _pending = null;
      await close();
      rethrow;
    } finally {
      _pending = null;
    }
  }

  void _fail(Object error) {
    final reply = _pending;
    if (reply != null && !reply.isCompleted) reply.completeError(error);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _fail(_closedError);
    final waiter = _waiting;
    if (waiter != null && _waiters.remove(waiter)) {
      waiter.completeError(_closedError);
    }
    _commands?.send(null);
    if (!_starting) {
      _events.close();
      _release();
    }
  }
}
