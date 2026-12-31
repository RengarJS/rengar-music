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
            {"id": "simulator-id", "name": "iPhone", "targetPlatform": "ios", "emulator": True},
            {"id": "macos", "name": "macOS", "targetPlatform": "darwin-arm64"},
        ]

    def select(self, devices, platform=None):
        result = subprocess.CompletedProcess([], 0, stdout=json.dumps(devices), stderr="")
        with patch.object(dev.subprocess, "run", return_value=result), redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            return dev.select_device(platform)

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
                    patch.object(subprocess, "run") as run:
                self.assertEqual(dev.start_ipad(), expected)
                run.assert_any_call(["xcrun", "simctl", "bootstatus", expected, "-b"], check=True)

    def test_ios_selects_simulator_among_other_platforms(self):
        self.assertEqual(self.select(self.devices, "ios"), "simulator-id")

    def test_multiple_ios_devices_allow_selection(self):
        devices = self.devices + [{"id": "phone-id", "name": "iPhone", "targetPlatform": "ios"}]
        with patch("builtins.input", return_value="2"):
            self.assertEqual(self.select(devices, "ios"), "phone-id")

    def test_no_matching_ios_device(self):
        self.assertIsNone(self.select(self.devices[1:], "ios"))

    def test_multiple_ios_devices_without_input_fail(self):
        devices = self.devices + [{"id": "phone-id", "targetPlatform": "ios"}]
        with patch("builtins.input", side_effect=EOFError):
            self.assertIsNone(self.select(devices, "ios"))

    def test_start_commands_select_environment(self):
        for entry, environment in ((dev.main, 'dev'), (dev.production, 'prod')):
            with patch('sys.argv', ['dev', '-d', 'device-id']), \
                    patch.object(dev, 'dart_defines', return_value=['define']) as defines, \
                    patch.object(dev.subprocess, 'Popen', side_effect=FileNotFoundError) as launch, \
                    redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(entry(), 1)
                defines.assert_called_once_with(environment)
                self.assertEqual(launch.call_args.args[0],
                                 [dev.FLUTTER, 'run', '--machine', '-d', 'device-id', 'define'])


if __name__ == "__main__":
    unittest.main()
