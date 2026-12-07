import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/ceru_manifest.dart';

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
    this.showAppLogo = false,
    this.hintText = '搜索歌曲或歌手',
  });

  final List<CeruProvider> providers;
  final String? selectedProvider;
  final ValueChanged<String> onPlatformSelected;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final VoidCallback? onTap;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool showAppLogo;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = providers
        .where((p) => p.id == selectedProvider)
        .firstOrNull;
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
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
          else
            PopupMenuButton<String>(
              tooltip: selected == null ? '暂无搜索平台，请先导入音源' : '切换搜索平台',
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
                      Icons.keyboard_arrow_down_rounded,
                      size: 17,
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
                              Icons.search_rounded,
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
                                          Icons.cancel_rounded,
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
                                  Icons.search_rounded,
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
  }
}

class PlatformIcon extends StatelessWidget {
  const PlatformIcon({super.key, required this.id, this.size = 22});

  final String? id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = switch (id) {
      'tx' ||
      'wy' ||
      'kg' ||
      'kw' ||
      'mg' ||
      'qs' => 'assets/platform_icons/$id.png',
      _ => null,
    };
    return SizedBox.square(
      dimension: size + 8,
      child: Center(
        child: asset == null
            ? Icon(
                id == 'mix' ? Icons.hub_rounded : Icons.graphic_eq_rounded,
                size: size,
                color: Theme.of(context).colorScheme.primary,
              )
            : Image.asset(
                asset,
                width: size,
                height: size,
                excludeFromSemantics: true,
              ),
      ),
    );
  }
}

class PlatformOption extends StatelessWidget {
  const PlatformOption({super.key, required this.provider});

  final CeruProvider provider;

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
