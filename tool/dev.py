#!/usr/bin/env python3
"""Run Flutter and hot reload after Dart source files change."""

import argparse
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
    with tempfile.TemporaryDirectory(prefix="rengar-flutter-") as temporary:
        pid_file = Path(temporary) / "flutter.pid"
        command = ["flutter", "run", "--pid-file", str(pid_file)]
        if args.device:
            command.extend(["-d", args.device])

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
