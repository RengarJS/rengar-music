import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/features/platform_widgets.dart';

const _windowChrome = MethodChannel('rengar_music/window_chrome');

const desktopTitleBarHeight = 48.0;

/// Shared desktop navigation and window controls.
class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({
    super.key,
    required this.controlsVisible,
    required this.onPointerActivity,
    this.isMacOS = false,
    this.isPad = false,
    this.showNavigation = true,
    this.glass = true,
    this.navigation,
  });

  final ValueListenable<bool> controlsVisible;
  final VoidCallback onPointerActivity;
  final bool isPad, isMacOS, showNavigation, glass;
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
    if (widget.isMacOS || widget.isPad) return;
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
    if (!widget.isMacOS && !widget.isPad) {
      _windowChrome.setMethodCallHandler(null);
    }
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
                          SolarIconsOutline.arrowLeft,
                          widget.navigation!.canGoBack
                              ? widget.navigation!.back
                              : null,
                        ),
                        _navigationButton(
                          '前进',
                          SolarIconsOutline.arrowRight,
                          widget.navigation!.canGoForward
                              ? widget.navigation!.forward
                              : null,
                        ),
                      ],
                    ),
                  ),
                if (widget.isPad)
                  const Spacer()
                else
                  Expanded(
                    child: GestureDetector(
                      key: const ValueKey('windows_title_drag_area'),
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => _invoke('startDrag'),
                      onDoubleTap: () => _invoke('toggleMaximize'),
                    ),
                  ),
                if (!widget.isMacOS && !widget.isPad) ...[
                  _button('最小化', SolarIconsOutline.minusSquare, 'minimize'),
                  _button(
                    '最大化或还原',
                    maximized
                        ? SolarIconsOutline.minimizeSquareMinimalistic
                        : SolarIconsOutline.maximizeSquareMinimalistic,
                    'toggleMaximize',
                  ),
                  _button('关闭窗口', SolarIconsOutline.closeSquare, 'close'),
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
                        padding: EdgeInsets.only(
                          left: widget.isPad ? 88 : 146,
                          right: widget.isPad
                              ? (MediaQuery.sizeOf(context).width < 480
                                    ? 12
                                    : 88)
                              : 146,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 360),
                          child: _TitleSearch(
                            title: widget.navigation!.pageTitle,
                            search: widget.navigation!.discoverySearch,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
            if (!widget.glass) return bar;
            final silk = context.silk;
            return AppGlass(
              key: const ValueKey("desktop_title_surface"),
              radius: 0,
              tint: silk.frostBg,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: silk.separator, width: 0.6),
                  ),
                ),
                child: bar,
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
  ) => InsetGlassIconButton(
    tooltip: label,
    onPressed: onPressed,
    diameter: 30,
    target: const Size.square(36),
    icon: Icon(icon, size: 18),
  );

  Widget _button(String tooltip, IconData icon, String action) {
    final silk = context.silk;
    final isClose = action == 'close';
    return Semantics(
      label: tooltip,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          hoverColor: isClose
              ? silk.red.withValues(alpha: 0.16)
              : silk.fillHover,
          highlightColor: isClose
              ? silk.red.withValues(alpha: 0.28)
              : silk.fillActive,
          onTap: () => _invoke(action),
          child: SizedBox(
            width: 46,
            height: desktopTitleBarHeight,
            child: Icon(icon, size: 17, color: silk.label2),
          ),
        ),
      ),
    );
  }
}

class _TitleSearch extends StatefulWidget {
  const _TitleSearch({required this.title, required this.search});
  final String? title;
  final Widget? search;
  @override
  State<_TitleSearch> createState() => _TitleSearchState();
}

class _TitleSearchState extends State<_TitleSearch> {
  bool expanded = false;

  @override
  void didUpdateWidget(_TitleSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.title != oldWidget.title) {
      expanded = false;
      if (widget.title != null && widget.search is MusicSearchBar) {
        (widget.search as MusicSearchBar).focusNode?.unfocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final showField = title == null || expanded;
    final hasSearch = widget.search != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return Row(
      children: [
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: showField ? 1.0 : 0.0),
            duration: duration,
            curve: Curves.easeInOutCubic,
            child: widget.search,
            builder: (context, progress, search) => Stack(
              alignment: Alignment.centerRight,
              children: [
                if (title != null && progress < 1)
                  IgnorePointer(
                    child: Opacity(
                      opacity: 1 - progress,
                      child: Padding(
                        padding: EdgeInsets.only(left: hasSearch ? 36 : 0),
                        child: Center(
                          child: Text(
                            title,
                            key: const ValueKey('desktop_page_title'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (search != null && (showField || progress > 0))
                  IgnorePointer(
                    ignoring: !showField,
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.centerRight,
                        widthFactor: progress,
                        child: Opacity(opacity: progress, child: search),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeInOutCubic,
          alignment: Alignment.centerRight,
          child: !hasSearch || title == null
              ? const SizedBox(width: 0, height: 36)
              : SizedBox(
                  width: 36,
                  child: InsetGlassIconButton(
                    tooltip: expanded ? '收起搜索' : '展开搜索',
                    diameter: 30,
                    target: const Size.square(36),
                    icon: Icon(
                      expanded ? Icons.close : SolarIconsOutline.magnifier,
                      size: 18,
                    ),
                    onPressed: () {
                      setState(() => expanded = !expanded);
                      final search = widget.search;
                      if (search is MusicSearchBar) {
                        if (expanded) {
                          search.focusNode?.requestFocus();
                        } else {
                          search.focusNode?.unfocus();
                        }
                      }
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
