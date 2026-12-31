#!/usr/bin/env python3
"""Build the x64 Windows installer using the version in pubspec.yaml."""

import os
from pathlib import Path
import platform
import shutil
import struct
import subprocess
import sys

from tool.build import PROJECT, read_version, run
from tool.environment import dart_defines


def configure_console_encoding():
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if callable(reconfigure):
            reconfigure(encoding="utf-8", errors="backslashreplace")


def verify_x64(executable):
    with executable.open("rb") as binary:
        if binary.read(2) != b"MZ":
            raise ValueError(f"不是有效的 Windows 可执行文件：{executable}")
        binary.seek(0x3C)
        offset_data = binary.read(4)
        if len(offset_data) != 4:
            raise ValueError(f"Windows 可执行文件不完整：{executable}")
        binary.seek(struct.unpack("<I", offset_data)[0])
        header = binary.read(6)
        if len(header) != 6 or header[:4] != b"PE\0\0" or header[4:] != b"\x64\x86":
            raise ValueError(f"Windows 主程序不是 x64 架构：{executable}")


def find_iscc():
    found = shutil.which("ISCC.exe")
    if found:
        return found
    for key in ("ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA"):
        root = os.environ.get(key)
        if root:
            candidate = Path(root) / "Inno Setup 6" / "ISCC.exe"
            if candidate.is_file():
                return str(candidate)
    return None


def main():
    configure_console_encoding()
    if sys.platform != "win32" or platform.machine().lower() not in ("amd64", "x86_64"):
        print("Windows x64 安装包需要在 64 位 x86 Windows 上构建。", file=sys.stderr)
        return 1
    compiler = find_iscc()
    if not compiler or not shutil.which("flutter"):
        print("请安装 Flutter、Visual Studio C++ 桌面开发工具和 Inno Setup 6。", file=sys.stderr)
        return 1
    try:
        _, match = read_version()
        version = ".".join(match.group(i) for i in (2, 3, 4))
        output = PROJECT / "build" / "installPackages" / f"RengarMusic-{version}-windows-x64-setup.exe"
        output.parent.mkdir(parents=True, exist_ok=True)
        output.unlink(missing_ok=True)
        run(["flutter", "build", "windows", "--release", *dart_defines("prod")])
        verify_x64(PROJECT / "build/windows/x64/runner/Release/RengarMusic.exe")
        run([compiler, f"/DAppVersion={version}", str(PROJECT / "windows/installer/setup.iss")])
        if not output.is_file():
            raise FileNotFoundError(f"未生成安装包：{output}")
        print(f"Windows x64 打包完成：{output}", flush=True)
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Windows x64 打包失败：{error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
