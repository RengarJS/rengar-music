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
                patch("builtins.input", side_effect=["2", "2", "", "2", "1"]):
            self.assertEqual(publish.choose_local(), ["ios", "macos"])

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
