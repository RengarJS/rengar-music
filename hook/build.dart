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
      defines: {
        if (input.config.code.targetOS == OS.linux) '_GNU_SOURCE': '1',
      },
      std: 'c11',
      libraries: [
        if (input.config.code.targetOS == OS.linux ||
            input.config.code.targetOS == OS.android)
          'm',
      ],
    ).run(input: input, output: output);
    await CBuilder.library(
      name: 'rengar_apple_audio',
      assetName: 'core/apple_audio_native.dart',
      sources: [
        'native/apple/apple_audio_native.c',
        'native/apple/temari_wasm.c',
        'native/apple/librempeg_wasm.c',
        'native/apple/wasm-rt-impl.c',
        'native/apple/wasm-rt-mem-impl.c',
        'native/apple/wasm-rt-exceptions-impl.c',
      ],
      includes: ['native/apple'],
      defines: {
        'WASM_RT_USE_MMAP': '0',
        if (input.config.code.targetOS == OS.linux) '_GNU_SOURCE': '1',
      },
      std: 'c11',
      libraries: [
        if (input.config.code.targetOS == OS.linux ||
            input.config.code.targetOS == OS.android)
          'm',
      ],
    ).run(input: input, output: output);
  });
}
