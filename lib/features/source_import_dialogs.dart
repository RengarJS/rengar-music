import 'package:rengar_music/core/app_glass.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music_models.dart';
import 'package:solar_icons/solar_icons.dart';

class SourceImportChoiceDialog extends StatelessWidget {
  const SourceImportChoiceDialog({super.key});

  @override
  Widget build(BuildContext context) => GlassAlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    scrollable: true,
    title: Text('导入插件'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ImportOption(
            icon: SolarIconsOutline.folderOpen,
            label: '从本地导入',
            onTap: () => Navigator.pop(context, false),
          ),
          const SizedBox(height: 12),
          _ImportOption(
            icon: SolarIconsOutline.linkRound,
            label: '从远程导入',
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
    ],
  );
}

class _ImportOption extends StatelessWidget {
  const _ImportOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 22, color: colors.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
              const SizedBox(width: 8),
              Icon(
                SolarIconsOutline.altArrowRight,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RemoteSourceImportDialog extends StatefulWidget {
  const RemoteSourceImportDialog({super.key});

  @override
  State<RemoteSourceImportDialog> createState() =>
      _RemoteSourceImportDialogState();
}

class _RemoteSourceImportDialogState extends State<RemoteSourceImportDialog> {
  var _url = '';

  void _submit() => Navigator.pop(context, _url.trim());

  @override
  Widget build(BuildContext context) => GlassAlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    scrollable: true,
    title: Text('从远程导入插件'),
    content: SizedBox(
      width: 400,
      child: TextField(
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: '插件 URL',
          hintText: 'https://example.org/plugin.js',
          prefixIcon: const Icon(SolarIconsOutline.linkRound, size: 20),
          border: const OutlineInputBorder(),
        ),
        onChanged: (value) => _url = value,
        onSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('导入')),
    ],
  );
}

class AdapterChoiceDialog extends StatefulWidget {
  const AdapterChoiceDialog({super.key, required this.adapters});

  final List<MusicSource> adapters;

  @override
  State<AdapterChoiceDialog> createState() => _AdapterChoiceDialogState();
}

class _AdapterChoiceDialogState extends State<AdapterChoiceDialog> {
  final _scrollController = ScrollController();
  var _isScrollable = false;
  var _showTopFade = false;
  var _showBottomFade = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncScrollState);
    _scheduleSyncScrollState();
  }

  @override
  void didUpdateWidget(covariant AdapterChoiceDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.adapters != widget.adapters) {
      _scheduleSyncScrollState();
    }
  }

  void _scheduleSyncScrollState() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollState());
  }

  void _syncScrollState() {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    final isScrollable = position.maxScrollExtent > 1;
    final showTop = isScrollable && position.pixels > 1;
    final showBottom =
        isScrollable && position.pixels < position.maxScrollExtent - 1;
    if (isScrollable != _isScrollable ||
        showTop != _showTopFade ||
        showBottom != _showBottomFade) {
      setState(() {
        _isScrollable = isScrollable;
        _showTopFade = showTop;
        _showBottomFade = showBottom;
      });
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_syncScrollState)
      ..dispose();
    super.dispose();
  }

  Widget _buildAdapterList() {
    Widget list = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: EdgeInsets.only(right: _isScrollable ? 10 : 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.adapters.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _AdapterOption(
                adapter: widget.adapters[i],
                onTap: () => Navigator.pop(context, widget.adapters[i]),
              ),
            ],
          ],
        ),
      ),
    );
    if (_showTopFade || _showBottomFade) {
      list = ShaderMask(
        shaderCallback: (bounds) {
          final fade = bounds.height <= 0
              ? 0.0
              : (18 / bounds.height).clamp(0.0, 0.25);
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _showTopFade ? Colors.transparent : Colors.black,
              Colors.black,
              Colors.black,
              _showBottomFade ? Colors.transparent : Colors.black,
            ],
            stops: [
              0.0,
              _showTopFade ? fade : 0.0,
              _showBottomFade ? 1.0 - fade : 1.0,
              1.0,
            ],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: list,
      );
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final maxListHeight = (MediaQuery.sizeOf(context).height * 0.42).clamp(
      160.0,
      324.0,
    );
    return GlassAlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: const Text('选择协议适配器'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.secondaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      SolarIconsOutline.shieldWarning,
                      size: 18,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '无法直接识别此文件。所选适配器将读取完整脚本，请只选择信任的适配器。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxListHeight),
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (_) {
                    _scheduleSyncScrollState();
                    return false;
                  },
                  child: Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: _isScrollable,
                    child: _buildAdapterList(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

class _AdapterOption extends StatelessWidget {
  const _AdapterOption({required this.adapter, required this.onTap});

  final MusicSource adapter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  SolarIconsOutline.plugCircle,
                  size: 22,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            adapter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        if (adapter.version.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            constraints: const BoxConstraints(maxWidth: 76),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surface.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              adapter.version,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      adapter.pluginId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                SolarIconsOutline.altArrowRight,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
