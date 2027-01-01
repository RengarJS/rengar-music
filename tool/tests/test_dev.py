import io
import json
import subprocess
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

from tool import dev


class DeviceSelectionTest(unittest.TestCase):
    def setUp(self):
        self.devices = [
            {"id": "simulator-id", "name": "iPhone 16", "targetPlatform": "ios", "emulator": True},
            {"id": "macos", "name": "macOS", "targetPlatform": "darwin-arm64"},
            {"id": "windows", "name": "Windows", "targetPlatform": "windows-x64"},
            {"id": "emulator-5554", "name": "sdk gphone64 x86 64", "targetPlatform": "android-x64", "emulator": True},
        ]

    def _completed(self, stdout, stderr="", returncode=0):
        return subprocess.CompletedProcess([], returncode, stdout=stdout, stderr=stderr)

    def test_no_device_arg_allows_manual_selection(self):
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(self.devices))), \
                patch("builtins.input", return_value="3"), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device(), "windows")

    def test_no_device_arg_auto_uses_single_device(self):
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps([self.devices[2]]))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device(), "windows")

    def test_no_device_arg_without_input_fails_when_multiple(self):
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(self.devices))), \
                patch("builtins.input", side_effect=EOFError), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertIsNone(dev.resolve_device())

    def test_windows_target_finds_windows_device(self):
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(self.devices))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("windows"), "windows")

    def test_windows_target_returns_none_when_missing(self):
        non_windows = [device for device in self.devices if device["id"] != "windows"]
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(non_windows))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertIsNone(dev.resolve_device("windows"))

    def test_macos_target_finds_macos_device(self):
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(self.devices))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("macos"), "macos")

    def test_ipad_prefers_booted_then_latest_runtime(self):
        older = {"name": "iPad mini", "udid": "old", "state": "Shutdown"}
        devices = {
            "runtime.iOS-16-4": [older],
            "runtime.iOS-26-3": [
                {"name": "iPhone", "state": "Booted"},
                {"name": "iPad Air", "udid": "air", "state": "Shutdown"},
                {"name": "Studio", "deviceTypeIdentifier": "type.iPad-Pro-11-inch-M5",
                 "udid": "pro", "state": "Shutdown"},
            ],
        }
        for state, expected in [("Shutdown", "pro"), ("Booted", "old")]:
            older["state"] = state
            with patch.object(subprocess, "check_output", return_value=json.dumps({"devices": devices})), \
                    patch.object(subprocess, "run") as run, \
                    redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(dev.start_ipad(), expected)
                run.assert_any_call(["xcrun", "simctl", "bootstatus", expected, "-b"], check=True)

    def test_iphone_prefers_physical_device_then_simulator(self):
        devices_with_phone = self.devices + [
            {"id": "real-iphone", "name": "张三的 iPhone", "targetPlatform": "ios", "emulator": False},
        ]
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(devices_with_phone))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("iphone"), "real-iphone")

        simulators = {
            "devices": {
                "runtime.iOS-18-0": [
                    {"name": "iPhone SE", "deviceTypeIdentifier": "type.iPhone-SE",
                     "udid": "se", "state": "Shutdown"},
                    {"name": "iPhone 16 Pro", "deviceTypeIdentifier": "type.iPhone-16-Pro",
                     "udid": "pro-16", "state": "Shutdown"},
                    {"name": "iPhone 16 Pro Max", "deviceTypeIdentifier": "type.iPhone-16-Pro-Max",
                     "udid": "max-16", "state": "Shutdown"},
                ],
                "runtime.iOS-17-5": [
                    {"name": "iPhone 15", "deviceTypeIdentifier": "type.iPhone-15",
                     "udid": "booted-15", "state": "Booted"},
                ],
            }
        }
        with patch.object(dev, "list_devices", return_value=self.devices), \
                patch.object(subprocess, "check_output", return_value=json.dumps(simulators)), \
                patch.object(subprocess, "run") as run, \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("iphone"), "booted-15")
            run.assert_any_call(["xcrun", "simctl", "bootstatus", "booted-15", "-b"], check=True)

        simulators["devices"]["runtime.iOS-17-5"][0]["state"] = "Shutdown"
        with patch.object(dev, "list_devices", return_value=self.devices), \
                patch.object(subprocess, "check_output", return_value=json.dumps(simulators)), \
                patch.object(subprocess, "run") as run, \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("iphone"), "pro-16")
            run.assert_any_call(["xcrun", "simctl", "bootstatus", "pro-16", "-b"], check=True)

    def test_ipad_prefers_physical_device_over_simulator(self):
        devices_with_ipad = self.devices + [
            {"id": "real-ipad", "name": "iPad Pro", "targetPlatform": "ios", "emulator": False},
        ]
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(devices_with_ipad))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("ipad"), "real-ipad")

    def test_android_prefers_physical_device_then_running_emulator(self):
        devices_with_phone = self.devices + [
            {"id": "adb-phone", "name": "Pixel 9", "targetPlatform": "android-arm64", "emulator": False},
        ]
        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(devices_with_phone))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("android"), "adb-phone")

        with patch.object(dev.subprocess, "run", return_value=self._completed(json.dumps(self.devices))), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("android"), "emulator-5554")

    def test_android_launches_emulator_when_none_running(self):
        emulators_output = (
            "2 available emulators:\n\n"
            "Id                    • Name                  • Manufacturer • Platform\n\n"
            "Pixel_8_API_35        • Pixel 8 API 35        • Google       • android\n"
            "Medium_Phone_API_37.0 • Medium Phone API 37.0 • Generic      • android\n"
            "apple_ios_simulator   • iOS Simulator         • Apple        • ios\n"
        )
        non_android = [device for device in self.devices if not device["targetPlatform"].startswith("android")]
        booted_android = non_android + [
            {"id": "emulator-5556", "name": "Medium Phone API 37.0", "targetPlatform": "android-x64", "emulator": True},
        ]

        responses = [
            self._completed(json.dumps(non_android)),
            self._completed(emulators_output),
            self._completed(""),
            self._completed(json.dumps(non_android)),
            self._completed(json.dumps(booted_android)),
        ]
        with patch.object(dev.subprocess, "run", side_effect=responses) as run, \
                patch.object(dev.time, "sleep"), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(dev.resolve_device("android"), "emulator-5556")
            self.assertEqual(
                run.call_args_list[2].args[0],
                [dev.FLUTTER, "emulators", "--launch", "Medium_Phone_API_37.0"],
            )

    def test_invalid_device_target_rejected_by_cli(self):
        with patch("sys.argv", ["dev", "-d", "ios"]), \
                redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as ctx:
                dev.main()
            self.assertEqual(ctx.exception.code, 2)

    def test_start_commands_select_environment(self):
        for entry, environment in ((dev.main, "dev"), (dev.production, "prod")):
            with patch("sys.argv", ["dev", "-d", "Windows"]), \
                    patch.object(dev, "resolve_device", return_value="windows") as resolve, \
                    patch.object(dev, "dart_defines", return_value=["define"]) as defines, \
                    patch.object(dev.subprocess, "Popen", side_effect=FileNotFoundError) as launch, \
                    redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(entry(), 1)
                resolve.assert_called_once_with("windows")
                defines.assert_called_once_with(environment)
                self.assertEqual(
                    launch.call_args.args[0],
                    [dev.FLUTTER, "run", "--machine", "-d", "windows", "define"],
                )


if __name__ == "__main__":
    unittest.main()
