import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/ceru_manifest.dart';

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
                Icons.graphic_eq_rounded,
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
