import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tool import publish


class PublishTests(unittest.TestCase):
    def test_default_cloud(self):
        with patch("builtins.input", return_value=""), patch.object(publish.build, "run") as run:
            self.assertEqual(publish.choose_local(), [])
            run.assert_not_called()

    @patch("shutil.which", return_value="/usr/bin/gh")
    def test_mac_selection(self, _which):
        with patch.object(publish.sys, "platform", "darwin"), patch.object(publish.build, "run"), \
                patch("builtins.input", side_effect=["2", "2", "", "1"]):
            self.assertEqual(publish.choose_local(), ["ios", "macos"])

    @patch.object(publish.sys, "platform", "darwin")
    @patch("shutil.which", return_value="/usr/bin/gh")
    def test_remote_selection_and_all_local(self, _which):
        publish.git("config", "rengar.windowsHost", "builder@windows")
        with patch.object(publish.build, "run") as run, patch("builtins.input", side_effect=["", "", "", "2"]):
            self.assertEqual(publish.choose_local(), ["windows"])
            self.assertEqual(run.call_args_list[0].args[0][-2:], ["builder@windows", "hostname"])
            self.assertEqual(publish.choose_local(True), list(publish.PACKAGES))

    @patch.object(publish.sys, "platform", "darwin")
    def test_build_only_never_publishes(self):
        publish.git("config", "rengar.windowsHost", "windows")
        with patch.object(publish.sys, "argv", ["publish", "--build-only"]), \
                patch.object(publish.build, "run") as run, patch.object(publish, "build_local") as build:
            self.assertEqual(publish.main(), 0)
            build.assert_called_once_with("1.0.0", list(publish.PACKAGES))
            self.assertEqual(run.call_count, 1)
            self.assertEqual(run.call_args.args[0][0], "ssh")
            self.assertEqual(publish.git("tag").stdout, "")

    @patch.object(publish.sys, "platform", "darwin")
    def test_remote_checksum_failure_preserves_previous_package(self):
        path = self.root / "build/installPackages" / publish.package_name("1.0.0", "windows")
        path.parent.mkdir(parents=True)
        path.write_bytes(b"previous")

        def transfer(command, **kwargs):
            if command[0] == "git":
                Path(command[4]).touch()
            if command[0] == "scp":
                Path(command[-1]).write_bytes(b"wrong")

        with patch.object(publish, "windows_host", return_value="windows"), \
                patch("subprocess.run", side_effect=transfer), patch("subprocess.call", return_value=0), \
                patch("subprocess.check_output", return_value="0" * 64), patch.object(publish.build, "run") as run:
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                publish.build_local("1.0.0", ["windows"])
            run.assert_not_called()
        self.assertEqual(path.read_bytes(), b"previous")

    def test_build_only_rejects_unsynced_sources(self):
        publish.build.PUBSPEC.write_text("version: 1.0.1+2\n")
        with patch.object(publish.sys, "argv", ["publish", "--build-only"]), \
                patch.object(publish, "check_local") as check:
            self.assertEqual(publish.main(), 1)
            check.assert_not_called()

    def test_invalid_ssh_target(self):
        publish.git("config", "rengar.windowsHost", "-oProxyCommand=bad")
        with self.assertRaisesRegex(ValueError, "SSH"):
            publish.windows_host()

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for module, key, value in [(publish, "PROJECT", self.root), (publish.build, "PUBSPEC", self.root / "pubspec.yaml")]:
            mock = patch.object(module, key, value)
            mock.start()
            self.addCleanup(mock.stop)
        publish.git("init", "-q")
        publish.git("config", "user.name", "Test")
        publish.git("config", "user.email", "test@example.org")
        publish.git("config", "commit.gpgSign", "false")
        publish.git("config", "tag.gpgSign", "false")
        publish.build.PUBSPEC.write_text("version: 1.0.0+1\n")
        notes = self.root / publish.NOTES_DIR / "v1.0.0.md"
        notes.parent.mkdir(parents=True)
        notes.write_text("notes")
        publish.git("add", ".")
        publish.git("commit", "-qm", "chore(release): v1.0.0")

    @patch("subprocess.check_output", return_value="main")
    def test_mixed_packages(self, _output):
        packages = self.root / "packages"
        packages.mkdir()
        paths = {key: packages / publish.package_name("1.0.0", key) for key in publish.PACKAGES}
        for path in paths.values():
            path.write_bytes(b"package")
        hashes = {"ios": publish.checksum(paths["ios"])}
        with patch.object(publish, "build_local", return_value=hashes), patch.object(publish.build, "run") as run:
            publish.git("add", "packages")
            publish.git("commit", "-qm", "chore(release): v1.0.0")
            publish.finish_release("1.0.0", ["ios"])
            self.assertIn("--draft", run.call_args.args[0])
            self.assertEqual(publish.local_hashes("v1.0.0"), hashes)
            publish.collect_packages("v1.0.0", packages)
            self.assertIn(paths["ios"].name, run.call_args.args[0])
            paths["ios"].write_bytes(b"wrong")
            with self.assertRaisesRegex(ValueError, "校验失败"):
                publish.collect_packages("v1.0.0", packages)
            paths["ios"].write_bytes(b"package")
            paths["android"].unlink()
            with self.assertRaisesRegex(ValueError, "缺少"):
                publish.collect_packages("v1.0.0", packages)

    @patch("subprocess.check_output", return_value="main")
    def test_all_local_tag_and_draft_include_windows(self, _output):
        hashes = {key: "a" * 64 for key in publish.PACKAGES}
        with patch.object(publish, "build_local", return_value=hashes), patch.object(publish.build, "run") as run:
            publish.finish_release("1.0.0", list(publish.PACKAGES))
            self.assertEqual(publish.local_hashes("v1.0.0"), hashes)
            files = [Path(arg).name for arg in run.call_args.args[0][-4:]]
            self.assertEqual(files, [publish.package_name("1.0.0", key) for key in publish.PACKAGES])

    def test_local_failure_does_not_tag(self):
        with patch.object(publish, "build_local", side_effect=ValueError("failed")):
            with self.assertRaises(ValueError):
                publish.finish_release("1.0.0", ["macos"])
        self.assertEqual(publish.git("tag").stdout, "")

    def test_cloud_only_needs_no_gh_or_local_build(self):
        with patch.object(publish.build, "run") as run:
            publish.finish_release("1.0.0", [])
            self.assertEqual(publish.local_hashes("v1.0.0"), {})
            for platform in publish.PACKAGES:
                (self.root / publish.package_name("1.0.0", platform)).write_bytes(b"cloud")
            publish.collect_packages("v1.0.0", self.root)
            run.assert_not_called()
