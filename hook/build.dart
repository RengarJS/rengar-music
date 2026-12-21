import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    await CBuilder.library(
      name: 'rengar_js',
      assetName: 'core/plugin_engine.dart',
      sources: [
        'native/plugin.c',
        for (final name in ['quickjs', 'libregexp', 'libunicode', 'dtoa'])
          'native/quickjs/$name.c',
      ],
      includes: ['native/quickjs'],
      std: 'c11',
      libraries: [
        if (input.config.code.targetOS == OS.linux ||
            input.config.code.targetOS == OS.android)
          'm',
      ],
    ).run(input: input, output: output);
  });
}
