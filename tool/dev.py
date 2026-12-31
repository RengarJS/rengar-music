#!/usr/bin/env python3
"""Run Flutter and hot reload after Dart source files change."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import time

from tool.environment import dart_defines

PROJECT = Path(__file__).resolve().parent.parent
SOURCE = PROJECT / "lib"
FLUTTER = "flutter.bat" if os.name == "nt" else "flutter"


def select_device(platform=None):
    try:
        result = subprocess.run(
            [FLUTTER, "devices", "--machine"],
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
        devices = [
            device for device in devices
            if isinstance(device, dict)
            and device.get("isSupported", True)
            and device.get("id")
        ]
        if platform:
            devices = [device for device in devices
                       if device.get("targetPlatform", "").lower() == platform]
    except (ValueError, TypeError):
        print("无法解析 Flutter 设备列表，请运行 flutter devices 检查环境。", file=sys.stderr)
        return None

    if not devices:
        label = f" {platform.upper()}" if platform else ""
        print(f"未找到 Flutter 支持的{label}设备，请连接真机或启动模拟器后重试。", file=sys.stderr)
        return None

    if len(devices) == 1:
        device = devices[0]
    else:
        print("检测到多个可用设备，请选择：", flush=True)
        for index, candidate in enumerate(devices, 1):
            name = candidate.get("name") or "未命名"
            platform = candidate.get("targetPlatform") or "未知平台"
            kind = "模拟器" if candidate.get("emulator") else "设备"
            print(f"  {index}. {name}（{platform}，{kind}，{candidate['id']}）", flush=True)
        while True:
            try:
                selection = input("请输入设备编号：").strip()
            except EOFError:
                print("无法读取设备选择，请使用 -d 指定设备 ID。", file=sys.stderr)
                return None
            if selection.isascii() and selection.isdigit():
                number = int(selection)
                if 1 <= number <= len(devices):
                    device = devices[number - 1]
                    break
            print(f"请输入 1 到 {len(devices)} 之间的编号。", flush=True)

    print(f"使用设备：{device.get('name') or '未命名'}（{device['id']}）", flush=True)
    return device["id"]


def start_ipad():
    try:
        output = subprocess.check_output(
            ["xcrun", "simctl", "list", "devices", "available", "--json"], text=True
        )
        candidates = []
        for runtime, devices in json.loads(output)["devices"].items():
            if ".iOS-" not in runtime:
                continue
            version = tuple(map(int, runtime.split(".iOS-")[-1].split("-")))
            for device in devices:
                model = device.get("deviceTypeIdentifier", device["name"])
                if model.split(".")[-1].startswith("iPad"):
                    priority = (device["state"] == "Booted", version, "iPad-Pro-11-inch" in model)
                    candidates.append((priority, device))
        if not candidates:
            print("未找到可用的 iPad 模拟器，请先在 Xcode 中添加。", file=sys.stderr)
            return None

        _, device = max(candidates, key=lambda item: item[0])
        udid = device["udid"]
        print(f"使用模拟器：{device['name']}（{udid}）", flush=True)
        subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True)
        subprocess.run(["open", "-a", "Simulator"], check=True)
        return udid
    except (OSError, subprocess.CalledProcessError, ValueError, KeyError) as error:
        print(f"无法启动 iPad 模拟器，请检查 macOS 上的 Xcode 环境。{error}", file=sys.stderr)
        return None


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


class FlutterSession:
    def __init__(self, process):
        self.process = process
        self.app_id = None
        self.ready = threading.Event()
        self.stopped = threading.Event()
        self.lock = threading.Lock()
        self.next_id = 0

    def read_output(self):
        for line in self.process.stdout:
            try:
                messages = json.loads(line)
            except ValueError:
                print(line, end="", flush=True)
                continue
            if not isinstance(messages, list):
                continue
            for message in messages:
                event = message.get("event")
                params = message.get("params", {})
                if event == "app.start":
                    self.app_id = params.get("appId")
                elif event == "app.started":
                    self.ready.set()
                elif event == "app.stop":
                    self.stopped.set()
                elif event == "app.log":
                    print(params.get("log", ""), flush=True)
                elif event == "app.progress" and params.get("message"):
                    print(params["message"], flush=True)
                elif message.get("error"):
                    print(f"Flutter 操作失败：{message['error']}", file=sys.stderr, flush=True)

    def send(self, method, **params):
        if not self.app_id or self.process.poll() is not None:
            return False
        with self.lock:
            self.next_id += 1
            request = [{"id": self.next_id, "method": method,
                        "params": {"appId": self.app_id, **params}}]
            try:
                self.process.stdin.write(json.dumps(request) + "\n")
                self.process.stdin.flush()
                return True
            except (BrokenPipeError, OSError, ValueError):
                return False


def forward_input(session, quit_requested):
    for line in sys.stdin:
        if session.process.poll() is not None:
            return
        command = line.strip()
        if command == "q":
            quit_requested.set()
            return
        if command in ("r", "R"):
            if not session.ready.is_set() or not session.send("app.restart", fullRestart=command == "R"):
                print("Flutter 还未准备好，请稍后重试。", flush=True)


def production():
    return main("prod")


def main(environment="dev"):
    parser = argparse.ArgumentParser(description="Run Flutter with automatic hot reload")
    parser.add_argument("-d", "--device", help="Flutter device ID, ios or ipad")
    args = parser.parse_args()
    if args.device and args.device.lower() == "ios":
        device = select_device("ios")
    elif args.device and args.device.lower() == "ipad":
        device = start_ipad()
    else:
        device = args.device or select_device()
    if not device:
        return 1
    command = [FLUTTER, "run", "--machine", "-d", device, *dart_defines(environment)]
    print(f"使用环境：{environment}", flush=True)
    try:
        process = subprocess.Popen(
            command, cwd=PROJECT, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            text=True, encoding="utf-8", errors="replace", bufsize=1,
            creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if os.name == "nt" else 0,
        )
    except FileNotFoundError:
        print("Flutter 不在 PATH 中，请先配置 Flutter 环境。", file=sys.stderr)
        return 1

    session = FlutterSession(process)
    quit_requested = threading.Event()
    threading.Thread(target=session.read_output, daemon=True).start()
    threading.Thread(target=forward_input, args=(session, quit_requested), daemon=True).start()
    previous = snapshot()
    changed_at = None
    print("正在监听 lib/ 中的 Dart 文件；保存后自动热重载。输入 q 并回车退出。", flush=True)
    try:
        while process.poll() is None and not session.stopped.is_set() and not quit_requested.is_set():
            time.sleep(0.5)
            current = snapshot()
            if current != previous:
                previous = current
                changed_at = time.monotonic()
            if changed_at is not None and time.monotonic() - changed_at >= 1 and session.ready.is_set():
                if session.send("app.restart", fullRestart=False):
                    print("Dart 文件已更改，正在热重载…", flush=True)
                    changed_at = None
    except KeyboardInterrupt:
        quit_requested.set()
    finally:
        if quit_requested.is_set() and process.poll() is None:
            print("正在关闭应用…", flush=True)
            # A stop request can be sent as soon as app.start supplies the ID.
            deadline = time.monotonic() + 15
            while not session.app_id and process.poll() is None and time.monotonic() < deadline:
                time.sleep(0.1)
            if session.send("app.stop"):
                session.stopped.wait(10)
        try:
            return process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.terminate()
            return process.wait()


if __name__ == "__main__":
    raise SystemExit(main())
