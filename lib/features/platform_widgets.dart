import 'package:rengar_music/core/app_glass.dart';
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = providers
        .where((p) => p.id == selectedProvider)
        .firstOrNull;
    final field = Container(
      height: compact ? 34 : 54,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(
          alpha: compact ? .72 : .16,
        ),
        borderRadius: BorderRadius.circular(18),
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
                                  : scheme.primary,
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
                                  style: DefaultTextStyle.of(context).style,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: onSubmitted,
                                  decoration: InputDecoration(
                                    hintText: hintText,
                                    border: InputBorder.none,
                                    isCollapsed: true,
                                  ),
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
                                  color: scheme.primary,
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
    if (compact) return field;
    final focus = focusNode;
    Widget surface(bool active) => AppGlass(
      radius: 18,
      tint: active ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      panel: active,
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
