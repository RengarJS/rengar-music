import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/core/plugin_manifest.dart';

class MusicSearchBar extends StatelessWidget {
  const MusicSearchBar({
    super.key,
    required this.providers,
    required this.selectedProvider,
    required this.onPlatformSelected,
    this.controller,
    this.focusNode,
    this.onTap,
    this.onSubmitted,
    this.autofocus = false,
    this.compact = false,
    this.showAppLogo = false,
    this.hintText = '搜索歌曲或歌手',
    this.history,
    this.onHistoryFocus,
    this.onHistoryRemove,
    this.onHistoryClear,
  });

  final List<PluginProvider> providers;
  final String? selectedProvider;
  final ValueChanged<String> onPlatformSelected;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final VoidCallback? onTap;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool compact;
  final bool showAppLogo;
  final String hintText;
  final List<String>? history;
  final VoidCallback? onHistoryFocus;
  final ValueChanged<String>? onHistoryRemove;
  final VoidCallback? onHistoryClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final silk = context.silk;
    final selected = providers
        .where((p) => p.id == selectedProvider)
        .firstOrNull;
    final field = Container(
      height: compact ? 34 : 50,
      decoration: BoxDecoration(
        color: compact ? silk.fill2 : silk.bgCell,
        borderRadius: BorderRadius.circular(compact ? 999 : 18),
        border: Border.all(
          color: silk.separator,
          width: 0.85,
        ),
      ),
      child: Row(
        children: [
          if (showAppLogo)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/app_icon.png',
                  width: 26,
                  height: 26,
                  excludeFromSemantics: true,
                ),
              ),
            )
          else if (compact)
            MenuAnchor(
              style: const MenuStyle(
                backgroundColor: WidgetStatePropertyAll(Colors.transparent),
                surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
                elevation: WidgetStatePropertyAll(0),
                padding: WidgetStatePropertyAll(EdgeInsets.zero),
              ),
              menuChildren: [
                AppGlass(
                  panel: true,
                  radius: 16,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: IntrinsicWidth(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final provider in providers)
                            MenuItemButton(
                              onPressed: () => onPlatformSelected(provider.id),
                              child: PlatformOption(provider: provider),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              builder: (context, menu, _) => Tooltip(
                message: selected == null ? '搜索插件未配置' : '切换搜索平台',
                child: InkWell(
                  onTap: providers.isEmpty
                      ? null
                      : () => menu.isOpen ? menu.close() : menu.open(),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10, right: 4),
                    child: Row(
                      children: [
                        PlatformIcon(id: selected?.id, size: 18),
                        const Icon(SolarIconsOutline.altArrowDown, size: 16),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            BubbleMenuButton<String>(
              tooltip: selected == null ? '搜索插件未配置' : '切换搜索平台',
              mobilePickerTitle: '切换搜索平台',
              enabled: providers.isNotEmpty,
              initialValue: selected?.id,
              onSelected: onPlatformSelected,
              itemBuilder: (_) => providers
                  .map(
                    (provider) => PopupMenuItem(
                      value: provider.id,
                      child: PlatformOption(provider: provider),
                    ),
                  )
                  .toList(),
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 5),
                child: Row(
                  children: [
                    PlatformIcon(id: selected?.id),
                    Icon(
                      SolarIconsOutline.altArrowDown,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          Container(width: 1, height: 22, color: scheme.outlineVariant),
          Expanded(
            child: SizedBox.expand(
              child: controller == null
                  ? InkWell(
                      onTap: onTap,
                      hoverColor: Colors.transparent,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(18),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10, right: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                hintText,
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Icon(
                              SolarIconsOutline.magnifier,
                              size: 21,
                              color: onTap == null
                                  ? scheme.onSurfaceVariant
                                  : scheme.actionForeground,
                            ),
                          ],
                        ),
                      ),
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => focusNode?.requestFocus(),
                        ),
                        Align(
                          alignment: Alignment.center,
                          child: Row(
                            children: [
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: controller,
                                  focusNode: focusNode,
                                  autofocus: autofocus,
                                  onTapOutside: compact && history != null
                                      ? (_) {}
                                      : null,
                                  style: DefaultTextStyle.of(context).style,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: onSubmitted,
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    focusedErrorBorder: InputBorder.none,
                                    filled: false,
                                    fillColor: Colors.transparent,
                                    contentPadding: EdgeInsets.zero,
                                    isCollapsed: true,
                                  ).copyWith(hintText: hintText),
                                ),
                              ),
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: controller!,
                                builder: (context, value, _) =>
                                    value.text.isEmpty
                                    ? const SizedBox.shrink()
                                    : IconButton(
                                        tooltip: '清空搜索',
                                        onPressed: () {
                                          controller!.clear();
                                          focusNode?.requestFocus();
                                        },
                                        icon: Icon(
                                          SolarIconsBold.closeCircle,
                                          color: scheme.onSurfaceVariant,
                                          size: 20,
                                        ),
                                      ),
                              ),
                              IconButton(
                                tooltip: '搜索',
                                onPressed: () =>
                                    onSubmitted?.call(controller!.text),
                                icon: Icon(
                                  SolarIconsOutline.magnifier,
                                  size: 21,
                                  color: scheme.actionForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
    // The compact search field shares the full-width title bar glass.
    if (compact && history != null && controller != null && focusNode != null) {
      return _SearchHistoryDropdown(
        controller: controller!,
        focusNode: focusNode!,
        history: history!,
        onFocus: onHistoryFocus,
        onSelected: onSubmitted,
        onRemove: onHistoryRemove,
        onClear: onHistoryClear,
        child: field,
      );
    }
    if (compact) return field;
    final focus = focusNode;
    Widget surface(bool active) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: active
            ? Border.all(color: silk.accent.withValues(alpha: 0.55), width: 1.2)
            : null,
        boxShadow: active
            ? [
                BoxShadow(
                  color: silk.accentGlow.withValues(alpha: 0.16),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : silk.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xff18120c).withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: field,
    );
    return focus == null
        ? surface(false)
        : ListenableBuilder(
            listenable: focus,
            builder: (_, _) => surface(focus.hasFocus),
          );
  }
}

class _SearchHistoryDropdown extends StatefulWidget {
  const _SearchHistoryDropdown({
    required this.controller,
    required this.focusNode,
    required this.history,
    required this.child,
    this.onFocus,
    this.onSelected,
    this.onRemove,
    this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> history;
  final Widget child;
  final VoidCallback? onFocus, onClear;
  final ValueChanged<String>? onSelected, onRemove;

  @override
  State<_SearchHistoryDropdown> createState() => _SearchHistoryDropdownState();
}

class _SearchHistoryDropdownState extends State<_SearchHistoryDropdown> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  final _tapGroup = Object();

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_update);
    widget.controller.addListener(_update);
    if (widget.focusNode.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _update();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _SearchHistoryDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_update);
      widget.focusNode.addListener(_update);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_update);
      widget.controller.addListener(_update);
    }
  }

  void _update() {
    if (widget.focusNode.hasFocus && widget.controller.text.isEmpty) {
      widget.onFocus?.call();
      if (!_portal.isShowing) _portal.show();
    } else if (_portal.isShowing) {
      _portal.hide();
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_update);
    widget.controller.removeListener(_update);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => Positioned(
        left: 0,
        top: 0,
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(0, 6),
          child: SizedBox(
            width: constraints.maxWidth,
            child: widget.history.isEmpty
                ? const SizedBox.shrink()
                : TapRegion(
                    groupId: _tapGroup,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: context.silk.popoverShadows,
                      ),
                      child: AppGlass(
                        panel: true,
                        radius: 16,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 320),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 16,
                                  right: 8,
                                ),
                                child: Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        '历史搜索',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    GlassButton.ghost(
                                      compact: true,
                                      onPressed: widget.onClear,
                                      label: const Text('清空'),
                                    ),
                                  ],
                                ),
                              ),
                              Flexible(
                                child: ListView(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  shrinkWrap: true,
                                  children: [
                                    for (final keyword in widget.history)
                                      ListTile(
                                        dense: true,
                                        title: Text(
                                          keyword,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onTap: () {
                                          widget.controller.text = keyword;
                                          widget.onSelected?.call(keyword);
                                        },
                                        trailing: IconButton(
                                          tooltip: '删除 $keyword',
                                          icon: const Icon(
                                            Icons.close,
                                            size: 18,
                                          ),
                                          onPressed: () =>
                                              widget.onRemove?.call(keyword),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: TapRegion(
          groupId: _tapGroup,
          onTapOutside: (_) => widget.focusNode.unfocus(),
          child: widget.child,
        ),
      ),
    ),
  );
}

class PlatformIcon extends StatelessWidget {
  const PlatformIcon({super.key, required this.id, this.size = 22});

  final String? id;
  static const names = {
    'aggregate': '聚合',
    'tx': 'QQ音乐',
    'wy': '网易云音乐',
    'kg': '酷狗音乐',
    'kw': '酷我音乐',
    'mg': '咪咕音乐',
    'qs': '汽水音乐',
    'am': 'Apple Music',
  };
  static const _iconFiles = {
    'aggregate': 'aggregate.png',
    'tx': 'tx.png',
    'wy': 'wy.png',
    'kg': 'kg.png',
    'kw': 'kw.png',
    'mg': 'mg.png',
    'qs': 'qs.png',
    'am': 'apple.png',
  };
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      id == null || id!.isEmpty ? '♪' : id!.characters.first.toUpperCase(),
      style: TextStyle(
        fontSize: size * .8,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
    final iconFile = _iconFiles[id];
    return SizedBox.square(
      dimension: size + 8,
      child: Center(
        child: iconFile == null
            ? fallback
            : Image.asset(
                'assets/platform_icons/$iconFile',
                width: size,
                height: size,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class PlatformOption extends StatelessWidget {
  const PlatformOption({super.key, required this.provider});

  final PluginProvider provider;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      PlatformIcon(id: provider.id),
      const SizedBox(width: 10),
      Flexible(child: Text(provider.name, overflow: TextOverflow.ellipsis)),
    ],
  );
}
