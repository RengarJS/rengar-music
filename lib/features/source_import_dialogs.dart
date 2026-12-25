import 'package:material_ui/material_ui.dart';

class SourceImportChoiceDialog extends StatelessWidget {
  const SourceImportChoiceDialog({super.key, this.name = '音源'});
  final String name;

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    scrollable: true,
    title: Text('导入$name'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ImportOption(
            icon: Icons.folder_open_rounded,
            label: '从本地导入',
            onTap: () => Navigator.pop(context, false),
          ),
          const SizedBox(height: 12),
          _ImportOption(
            icon: Icons.link_rounded,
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
                child: Icon(icon, color: colors.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class RemoteSourceImportDialog extends StatefulWidget {
  const RemoteSourceImportDialog({super.key, this.name = '音源'});
  final String name;

  @override
  State<RemoteSourceImportDialog> createState() =>
      _RemoteSourceImportDialogState();
}

class _RemoteSourceImportDialogState extends State<RemoteSourceImportDialog> {
  var _url = '';

  void _submit() => Navigator.pop(context, _url.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    scrollable: true,
    title: Text('从远程导入${widget.name}'),
    content: SizedBox(
      width: 400,
      child: TextField(
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: '${widget.name} URL',
          hintText: 'https://example.org/plugin.js',
          prefixIcon: const Icon(Icons.link_rounded),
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
