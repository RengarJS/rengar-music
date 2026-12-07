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


if __name__ == "__main__":
    unittest.main()
