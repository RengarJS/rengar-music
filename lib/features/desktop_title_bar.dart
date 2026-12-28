import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/glass_settings.dart';
import 'package:rengar_music/core/desktop_navigation.dart';

const _windowChrome = MethodChannel('rengar_music/window_chrome');

const desktopTitleBarHeight = 48.0;

/// Shared desktop navigation and window controls.
class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({
    super.key,
    required this.controlsVisible,
    required this.onPointerActivity,
    this.isMacOS = false,
    this.showNavigation = true,
    this.glass = true,
    this.navigation,
  });

  final ValueListenable<bool> controlsVisible;
  final VoidCallback onPointerActivity;
  final bool isMacOS, showNavigation, glass;
  final DesktopNavigation? navigation;

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar> {
  bool maximized = false;
  bool receivedChange = false;

  @override
  void initState() {
    super.initState();
    if (widget.isMacOS) return;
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
    if (!widget.isMacOS) _windowChrome.setMethodCallHandler(null);
    super.dispose();
  }

  void _invoke(String method) {
    unawaited(_windowChrome.invokeMethod<void>(method).catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) {
    // The title bar is a sibling of the Navigator, outside its tooltip overlay.
    return Overlay.wrap(
      child: Align(alignment: Alignment.topCenter, child: _buildBar(context)),
    );
  }

  Widget _buildBar(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.controlsVisible,
    builder: (context, visible, child) => ClipRect(
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, -1),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOutCubic,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: child,
            ),
          ),
        ),
      ),
    ),
    child: MouseRegion(
      onHover: (_) => widget.onPointerActivity(),
      child: SizedBox(
        height: desktopTitleBarHeight,
        child: Builder(
          builder: (context) {
            final controls = Row(
              children: [
                SizedBox(width: widget.isMacOS ? 78 : 12),
                if (widget.showNavigation && widget.navigation != null)
                  ListenableBuilder(
                    listenable: widget.navigation!,
                    builder: (context, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _navigationButton(
                          '返回',
                          SolarIconsOutline.roundArrowLeft,
                          widget.navigation!.canGoBack
                              ? widget.navigation!.back
                              : null,
                        ),
                        _navigationButton(
                          '前进',
                          SolarIconsOutline.roundArrowRight,
                          widget.navigation!.canGoForward
                              ? widget.navigation!.forward
                              : null,
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('windows_title_drag_area'),
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => _invoke('startDrag'),
                    onDoubleTap: () => _invoke('toggleMaximize'),
                  ),
                ),
                if (!widget.isMacOS) ...[
                  _button(
                    context,
                    '最小化',
                    SolarIconsOutline.minusSquare,
                    'minimize',
                  ),
                  _button(
                    context,
                    '最大化或还原',
                    maximized
                        ? SolarIconsOutline.minimizeSquareMinimalistic
                        : SolarIconsOutline.maximizeSquareMinimalistic,
                    'toggleMaximize',
                  ),
                  _button(
                    context,
                    '关闭窗口',
                    SolarIconsOutline.closeSquare,
                    'close',
                    close: true,
                  ),
                ],
              ],
            );
            final bar = Stack(
              fit: StackFit.expand,
              children: [
                controls,
                if (widget.showNavigation && widget.navigation != null)
                  ListenableBuilder(
                    listenable: widget.navigation!,
                    builder: (context, _) => Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 186),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 360),
                          child: widget.navigation!.discoverySearch,
                        ),
                      ),
                    ),
                  ),
              ],
            );
            if (!widget.glass) return bar;
            final colors = Theme.of(context).colorScheme;
            return ValueListenableBuilder(
              valueListenable: GlassSettings.current,
              child: AppGlass(radius: 0, child: bar),
              builder: (context, settings, child) => DecoratedBox(
                key: const ValueKey('desktop_title_surface'),
                decoration: BoxDecoration(
                  gradient: settings.enabled
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            colors.primary.withValues(alpha: .16),
                            colors.surfaceContainerLow,
                            colors.tertiary.withValues(alpha: .12),
                          ],
                        )
                      : null,
                  border: settings.enabled
                      ? Border(
                          bottom: BorderSide(
                            color: colors.outlineVariant.withValues(alpha: .45),
                            width: 0,
                          ),
                        )
                      : null,
                ),
                child: child,
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _navigationButton(
    String label,
    IconData icon,
    VoidCallback? onPressed,
  ) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
    icon: Icon(icon, size: 24),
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
        child: SizedBox(
          width: 46,
          height: desktopTitleBarHeight,
          child: Icon(icon, size: 17),
        ),
      ),
    ),
  );
}
