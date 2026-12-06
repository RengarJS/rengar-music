import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _windowChrome = MethodChannel('rengar_music/window_chrome');

/// Window controls above the content extended into the Windows caption area.
class WindowsTitleBar extends StatefulWidget {
  const WindowsTitleBar({super.key});

  @override
  State<WindowsTitleBar> createState() => _WindowsTitleBarState();
}

class _WindowsTitleBarState extends State<WindowsTitleBar> {
  bool maximized = false;
  bool receivedChange = false;

  @override
  void initState() {
    super.initState();
    _windowChrome.setMethodCallHandler((call) async {
      if (call.method == 'maximizedChanged' &&
          call.arguments is bool &&
          mounted) {
        receivedChange = true;
        setState(() => maximized = call.arguments as bool);
      }
    });
    _loadMaximized();
  }

  Future<void> _loadMaximized() async {
    try {
      final value = await _windowChrome.invokeMethod<bool>('isMaximized');
      if (mounted && !receivedChange && value != null) {
        setState(() => maximized = value);
      }
    } on PlatformException {
      // The window may have closed before its state was read.
    } on MissingPluginException {
      // The native window is unavailable in widget previews.
    }
  }

  @override
  void dispose() {
    _windowChrome.setMethodCallHandler(null);
    super.dispose();
  }

  void _invoke(String method) {
    unawaited(_windowChrome.invokeMethod<void>(method).catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: Row(
      children: [
        Expanded(
          child: GestureDetector(
            key: const ValueKey('windows_title_drag_area'),
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _invoke('startDrag'),
            onDoubleTap: () => _invoke('toggleMaximize'),
          ),
        ),
        _button(context, '最小化', Icons.horizontal_rule_rounded, 'minimize'),
        _button(
          context,
          '最大化或还原',
          maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
          'toggleMaximize',
        ),
        _button(context, '关闭窗口', Icons.close_rounded, 'close', close: true),
      ],
    ),
  );

  Widget _button(
    BuildContext context,
    String tooltip,
    IconData icon,
    String action, {
    bool close = false,
  }) => Semantics(
    label: tooltip,
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _invoke(action),
        hoverColor: close
            ? Colors.red
            : Theme.of(context).colorScheme.onSurface.withValues(alpha: .1),
        child: SizedBox(width: 46, height: 32, child: Icon(icon, size: 16)),
      ),
    ),
  );
}
