import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _windowChrome = MethodChannel('rengar_music/window_chrome');

/// Window controls above the content extended into the Windows caption area.
class WindowsTitleBar extends StatelessWidget {
  const WindowsTitleBar({super.key});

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
        _button(context, '最小化', Icons.minimize_rounded, 'minimize'),
        _button(context, '最大化或还原', Icons.crop_square_rounded, 'toggleMaximize'),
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
