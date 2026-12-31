#!/usr/bin/env python3
"""Build a signed Android ARM64 APK using the current project version."""

import shutil
import subprocess
import sys
import zipfile

from tool.build import PROJECT, read_version, run
from tool.environment import dart_defines


def verify_arm64(apk):
    with zipfile.ZipFile(apk) as archive:
        libraries = [name for name in archive.namelist() if name.startswith('lib/') and name.endswith('.so')]
        required = {'lib/arm64-v8a/libflutter.so', 'lib/arm64-v8a/libapp.so'}
        if not required.issubset(libraries):
            raise ValueError('APK 缺少 Android ARM64 Flutter 运行库或应用代码。')
        for name in libraries:
            if not name.startswith('lib/arm64-v8a/'):
                raise ValueError(f'APK 包含非 ARM64 原生库：{name}')
            with archive.open(name) as library:
                header = library.read(20)
            if len(header) < 20 or header[:6] != b'\x7fELF\x02\x01' or header[18:20] != b'\xb7\x00':
                raise ValueError(f'APK 原生库不是有效的 ARM64 ELF：{name}')


def main():
    if not shutil.which('flutter'):
        print('请先安装 Flutter。', file=sys.stderr)
        return 1
    try:
        _, match = read_version()
        version = '.'.join(match.group(i) for i in (2, 3, 4))
        output = PROJECT / 'build/installPackages' / f'RengarMusic-{version}-android-arm64.apk'
        output.parent.mkdir(parents=True, exist_ok=True)
        output.unlink(missing_ok=True)
        run(['flutter', 'build', 'apk', '--release', '--target-platform', 'android-arm64', *dart_defines('prod')])
        apk = PROJECT / 'build/app/outputs/flutter-apk/app-release.apk'
        verify_arm64(apk)
        shutil.copyfile(apk, output)
        print(f'Android ARM64 打包完成：{output}', flush=True)
        return 0
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        print(f'Android ARM64 打包失败：{error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
