import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    await CBuilder.library(
      name: 'rengar_quickjs',
      flags: [
        if (input.config.code.targetOS == OS.windows) ...[
          '/experimental:c11atomics',
          '/utf-8',
        ],
      ],
      assetName: 'core/plugin_worker.dart',
      sources: ['native/quickjs/quickjs-amalgam.c', 'native/quickjs/bridge.c'],
      defines: {
        'QJS_ENABLE_WASM': '1',
        'QUICKJS_NG_BUILD': '1',
        '_GNU_SOURCE': '1',
        if (input.config.code.targetOS == OS.windows) ...{
          'WIN32_LEAN_AND_MEAN': '1',
          '_WIN32_WINNT': '0x0601',
        },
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
