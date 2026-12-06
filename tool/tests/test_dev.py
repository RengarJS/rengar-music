import io
import json
import subprocess
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch
from unittest.mock import Mock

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


class FlutterSessionTests(unittest.TestCase):
    def test_events_and_commands(self):
        process = Mock()
        process.poll.return_value = None
        process.stdin = io.StringIO()
        process.stdout = io.StringIO(
            '[{"event":"app.start","params":{"appId":"app-1"}}]\n'
            '[{"event":"app.started","params":{"appId":"app-1"}}]\n'
            '[{"event":"app.stop","params":{"appId":"app-1"}}]\n'
        )
        session = dev.FlutterSession(process)
        session.read_output()
        self.assertTrue(session.ready.is_set())
        self.assertTrue(session.stopped.is_set())
        self.assertTrue(session.send("app.restart", fullRestart=False))
        self.assertTrue(session.send("app.stop"))
        commands = [json.loads(line)[0] for line in process.stdin.getvalue().splitlines()]
        self.assertEqual(commands[0]["params"], {"appId": "app-1", "fullRestart": False})
        self.assertEqual(commands[1]["method"], "app.stop")

    def test_does_not_send_before_app_id(self):
        session = dev.FlutterSession(Mock())
        self.assertFalse(session.send("app.stop"))

    def test_quit_and_manual_reload_input(self):
        process = Mock()
        process.poll.return_value = None
        process.stdin = io.StringIO()
        session = dev.FlutterSession(process)
        session.app_id = "app-1"
        session.ready.set()
        quit_requested = dev.threading.Event()
        with patch.object(dev.sys, "stdin", io.StringIO("r\nR\nq\n")):
            dev.forward_input(session, quit_requested)
        commands = [json.loads(line)[0] for line in process.stdin.getvalue().splitlines()]
        self.assertEqual([c["params"]["fullRestart"] for c in commands], [False, True])
        self.assertTrue(quit_requested.is_set())


if __name__ == "__main__":
    unittest.main()
