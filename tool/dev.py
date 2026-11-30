#!/usr/bin/env python3
"""Run Flutter and hot reload after Dart source files change."""

import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import threading
import time

PROJECT = Path(__file__).resolve().parent.parent
SOURCE = PROJECT / "lib"


def find_ios_simulator():
    try:
        result = subprocess.run(
            ["flutter", "devices", "--machine"],
            cwd=PROJECT,
            capture_output=True,
            text=True,
            check=True,
        )
    except FileNotFoundError:
        print("Flutter 不在 PATH 中，请先配置 Flutter 环境。", file=sys.stderr)
        return None
    except subprocess.CalledProcessError as error:
        detail = (error.stderr or error.stdout or "").strip()
        print("无法获取 Flutter 设备列表。" + (f"\n{detail}" if detail else ""), file=sys.stderr)
        return None

    try:
        devices = json.loads(result.stdout)
        if not isinstance(devices, list):
            raise ValueError
        simulators = [
            device for device in devices
            if isinstance(device, dict)
            and device.get("targetPlatform") == "ios"
            and device.get("emulator") is True
            and device.get("isSupported", True)
            and device.get("id")
        ]
    except (ValueError, TypeError):
        print("无法解析 Flutter 设备列表，请运行 flutter devices 检查环境。", file=sys.stderr)
        return None

    if not simulators:
        print("未找到已启动的 iOS 模拟器，请先启动模拟器后重试。", file=sys.stderr)
        return None

    simulator = simulators[0]
    print(f"使用 iOS 模拟器：{simulator.get('name', '未命名')}（{simulator['id']}）", flush=True)
    if len(simulators) > 1:
        print("检测到多个 iOS 模拟器，已选择第一个；可通过 -d 指定其他设备。", flush=True)
    return simulator["id"]


def snapshot():
    files = {}
    for directory, _, names in os.walk(SOURCE):
        for name in names:
            if name.endswith(".dart"):
                path = Path(directory) / name
                try:
                    stat = path.stat()
                    files[str(path)] = (stat.st_mtime_ns, stat.st_size)
                except FileNotFoundError:
                    pass
    return files


def send_signal(pid_file, sig):
    try:
        pid = int(pid_file.read_text().strip())
        os.kill(pid, sig)
        return True
    except (FileNotFoundError, ValueError, ProcessLookupError, PermissionError):
        return False


def forward_input(process, pid_file):
    for line in sys.stdin:
        if process.poll() is not None:
            return
        command = line.strip()
        if command == "q":
            process.terminate()
            return
        if command in ("r", "R"):
            sig = signal.SIGUSR1 if command == "r" else signal.SIGUSR2
            if not send_signal(pid_file, sig):
                print("Flutter 还未准备好，请稍后重试。", flush=True)


def main():
    parser = argparse.ArgumentParser(description="Run Flutter with automatic hot reload")
    parser.add_argument("-d", "--device", help="Flutter device ID")
    args = parser.parse_args()
    device = args.device or find_ios_simulator()
    if not device:
        return 1
    with tempfile.TemporaryDirectory(prefix="rengar-flutter-") as temporary:
        pid_file = Path(temporary) / "flutter.pid"
        command = ["flutter", "run", "--pid-file", str(pid_file), "-d", device]

        try:
            process = subprocess.Popen(command, cwd=PROJECT, stdin=subprocess.DEVNULL)
        except FileNotFoundError:
            print("Flutter 不在 PATH 中，请先配置 Flutter 环境。", file=sys.stderr)
            return 1

        previous = snapshot()
        changed_at = None
        threading.Thread(target=forward_input, args=(process, pid_file), daemon=True).start()
        print("正在监听 lib/ 中的 Dart 文件；保存后自动热重载。输入 q 并回车退出。", flush=True)
        try:
            while process.poll() is None:
                time.sleep(0.5)
                current = snapshot()
                if current != previous:
                    previous = current
                    changed_at = time.monotonic()
                if changed_at is not None and time.monotonic() - changed_at >= 1:
                    # Flutter writes the PID file only when its signal handlers are ready.
                    if send_signal(pid_file, signal.SIGUSR1):
                        print("Dart 文件已更改，正在热重载…", flush=True)
                        changed_at = None
        except KeyboardInterrupt:
            process.terminate()
        return process.wait()


if __name__ == "__main__":
    raise SystemExit(main())
