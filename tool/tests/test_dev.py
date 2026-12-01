import io
import json
import subprocess
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

from tool import dev


class DeviceSelectionTests(unittest.TestCase):
    def select(self, devices, inputs=None):
        result = subprocess.CompletedProcess([], 0, stdout=json.dumps(devices), stderr="")
        output, errors = io.StringIO(), io.StringIO()
        with patch.object(dev.subprocess, "run", return_value=result), \
             patch("builtins.input", side_effect=inputs), \
             redirect_stdout(output), redirect_stderr(errors):
            selected = dev.select_device()
        return selected, output.getvalue(), errors.getvalue()

    def test_single_physical_device_is_selected(self):
        selected, _, _ = self.select([
            {"id": "phone", "name": "iPhone", "targetPlatform": "ios", "emulator": False}
        ])
        self.assertEqual(selected, "phone")

    def test_multiple_devices_retry_invalid_selection(self):
        selected, output, _ = self.select([
            {"id": "phone", "name": "iPhone", "targetPlatform": "ios", "emulator": False},
            {"id": "sim", "name": "Simulator", "targetPlatform": "ios", "emulator": True},
            {"id": "unsupported", "isSupported": False},
        ], ["0", "abc", "2"])
        self.assertEqual(selected, "sim")
        self.assertIn("请输入 1 到 2", output)
        self.assertNotIn("unsupported", output)

    def test_multiple_devices_without_input_explain_device_flag(self):
        selected, _, errors = self.select([{"id": "a"}, {"id": "b"}], EOFError())
        self.assertIsNone(selected)
        self.assertIn("-d", errors)

    def test_no_supported_devices(self):
        selected, _, errors = self.select([{"id": "a", "isSupported": False}])
        self.assertIsNone(selected)
        self.assertIn("未找到", errors)


if __name__ == "__main__":
    unittest.main()
