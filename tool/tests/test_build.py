import io
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

from tool import build


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.project = Path(self.temporary.name)
        self.pubspec = self.project / "pubspec.yaml"
        self.pubspec.write_text("name: test\nversion: 0.2.9+7 # release\n\nother: value\n")
        background = self.project / "assets/macos/dmg-background.png"
        background.parent.mkdir(parents=True)
        background.write_bytes(b"background")

    def run_build(self, inputs, ios, macos):
        out, err = io.StringIO(), io.StringIO()
        with patch.object(build, "PROJECT", self.project), \
             patch.object(build, "PUBSPEC", self.pubspec), \
             patch.object(build.sys, "platform", "darwin"), \
             patch.object(build.shutil, "which", return_value="/bin/tool"), \
             patch.object(build, "build_ipa", side_effect=ios), \
             patch.object(build, "build_dmg", side_effect=macos), \
             patch("builtins.input", side_effect=inputs), \
             patch.object(build.sys, "argv", ["build"]), \
             redirect_stdout(out), redirect_stderr(err):
            result = build.main()
        return result, out.getvalue(), err.getvalue()

    @staticmethod
    def artifact(path):
        path.write_bytes(b"artifact")

    def test_version_choices_and_build_number(self):
        for selection, expected in [("1", "0.2.9"), ("2", "0.2.10"),
                                    ("3", "0.3.0"), ("4", "1.0.0")]:
            with self.subTest(selection=selection):
                self.pubspec.write_text("version: 0.2.9+7 # release\n\nother: value\n")
                result, _, _ = self.run_build([selection], self.artifact, self.artifact)
                self.assertEqual(result, 0)
                self.assertEqual(self.pubspec.read_text(), f"version: {expected}+8 # release\n\nother: value\n")
                self.assertTrue((self.project / f"build/installPackages/RengarMusic-{expected}-ios-arm-64.ipa").is_file())
                self.assertTrue((self.project / f"build/installPackages/RengarMusic-{expected}-macos-arm-64.dmg").is_file())

    def test_ci_build_keeps_version_and_does_not_prompt(self):
        with patch.object(build, "PROJECT", self.project), \
             patch.object(build, "PUBSPEC", self.pubspec), \
             patch.object(build.sys, "platform", "darwin"), \
             patch.object(build.shutil, "which", return_value="/bin/tool"), \
             patch.object(build, "build_ipa", side_effect=self.artifact), \
             patch.object(build, "build_dmg", side_effect=self.artifact), \
             patch("builtins.input", side_effect=AssertionError("unexpected prompt")), \
             patch.object(build.sys, "argv", ["build", "--ci"]), \
             redirect_stdout(io.StringIO()):
            self.assertEqual(build.main(), 0)
        self.assertEqual(self.pubspec.read_text(), "name: test\nversion: 0.2.9+7 # release\n\nother: value\n")
        self.assertTrue((self.project / "build/installPackages/RengarMusic-0.2.9-ios-arm-64.ipa").is_file())

    def test_invalid_input_retries_and_eof_does_not_update(self):
        result, output, _ = self.run_build(["x", "2"], self.artifact, self.artifact)
        self.assertEqual(result, 0)
        self.assertIn("请输入 1 到 4", output)
        self.pubspec.write_text("version: 0.2.9+7\n")
        result, _, errors = self.run_build(EOFError(), self.artifact, self.artifact)
        self.assertEqual(result, 1)
        self.assertIn("版本未更新", errors)
        self.assertEqual(self.pubspec.read_text(), "version: 0.2.9+7\n")

    def test_failure_keeps_version_and_builds_other_platform(self):
        failure = subprocess.CalledProcessError(1, ["flutter"])
        result, _, errors = self.run_build(["2"], failure, self.artifact)
        self.assertEqual(result, 1)
        self.assertIn("iOS 打包失败", errors)
        self.assertIn("version: 0.2.10+8", self.pubspec.read_text())
        self.assertTrue((self.project / "build/installPackages/RengarMusic-0.2.10-macos-arm-64.dmg").is_file())

    def test_clears_previous_packages_after_version_selection(self):
        output_dir = self.project / "build/installPackages"
        (output_dir / "old-directory").mkdir(parents=True)
        (output_dir / "old-directory/old").write_text("old")
        (output_dir / "old.ipa").write_text("old")
        external = self.project / "keep"
        external.mkdir()
        (external / "data").write_text("keep")
        (output_dir / "link").symlink_to(external)
        result, _, _ = self.run_build(["1"], self.artifact, self.artifact)
        self.assertEqual(result, 0)
        self.assertEqual(sorted(path.name for path in output_dir.iterdir()), [
            "RengarMusic-0.2.9-ios-arm-64.ipa", "RengarMusic-0.2.9-macos-arm-64.dmg"])
        self.assertTrue((external / "data").exists())

    def test_arm64_validation_rejects_universal_or_wrong_architecture(self):
        app = self.project / "Runner.app"
        app.mkdir()
        (app / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": "Runner"}))
        with patch.object(build.subprocess, "run") as run:
            run.return_value.stdout = "arm64\n"
            build.verify_arm64(app)
            self.assertEqual(run.call_args.args[0], ["lipo", "-archs", str(app / "Runner")])
            for archs in ("arm64 x86_64", "x86_64", ""):
                run.return_value.stdout = archs
                with self.assertRaises(ValueError):
                    build.verify_arm64(app)

    def test_rejects_invalid_or_prerelease_version(self):
        for version in ("01.2.3+1", "1.2.3-beta+1", "1.2.3+0", "1.2.3"):
            with self.subTest(version=version):
                self.pubspec.write_text(f"version: {version}\n")
                with patch.object(build, "PUBSPEC", self.pubspec):
                    with self.assertRaises(ValueError):
                        build.read_version()

    def test_macos_entitlements_validation(self):
        entitlements_path = self.project / "macos/Runner/Release.entitlements"
        entitlements_path.parent.mkdir(parents=True)
        expected = {
            "com.apple.security.app-sandbox": True,
            "com.apple.security.files.user-selected.read-write": True,
        }
        entitlements_path.write_bytes(plistlib.dumps(expected))
        app = self.project / "RengarMusic.app"
        app.mkdir()
        with patch.object(build, "PROJECT", self.project), patch.object(build.subprocess, "run") as run:
            run.return_value.stdout = plistlib.dumps(expected)
            build.verify_macos_entitlements(app)
            self.assertEqual(
                run.call_args.args[0],
                ["codesign", "-d", "--entitlements", ":-", str(app)],
            )
            for payload in (b"", plistlib.dumps({"com.apple.security.app-sandbox": True})):
                run.return_value.stdout = payload
                with self.assertRaises(ValueError):
                    build.verify_macos_entitlements(app)

    def test_ipa_and_dmg_packaging_commands(self):
        ios_app = self.project / "build/ios/iphoneos/Runner.app"
        ios_app.mkdir(parents=True)
        mac_app = self.project / "build/macos/Build/Products/Release/Music.app"
        mac_app.mkdir(parents=True)
        name = self.project / "macos/Flutter/ephemeral/.app_filename"
        name.parent.mkdir(parents=True)
        name.write_text("Music.app\n")
        commands = []

        def capture(command, env=None):
            if env is not None:
                self.assertEqual(
                    Path(env["XCODE_XCCONFIG_FILE"]).read_text(),
                    "CODE_SIGN_STYLE = Manual\n"
                    "CODE_SIGN_IDENTITY = -\n"
                    "DEVELOPMENT_TEAM =\n"
                    "PROVISIONING_PROFILE_SPECIFIER =\n"
                    "ARCHS = arm64\n"
                    "ONLY_ACTIVE_ARCH = NO\n",
                )
                self.assertEqual(env["FLUTTER_MACOS_ARM64_ONLY"], "true")
            if command[0] == "ditto":
                self.assertTrue((Path(command[-2]) / "Runner.app").is_dir())
            if command[0] == "hdiutil" and "-srcfolder" in command:
                staging = Path(command[command.index("-srcfolder") + 1])
                self.assertTrue((staging / "Music.app").is_dir())
                self.assertEqual((staging / "Applications").readlink(), Path("/Applications"))
                self.assertTrue((staging / ".background/background.png").is_file())
            if command[0] == "osascript":
                self.assertIn('set bounds of dmgWindow to {100, 100, 820, 560}', command[-1])
                self.assertIn('set position of item "Music.app" of dmgWindow', command[-1])
                self.assertIn(".background/background.png", command[-1])
            commands.append(command)

        with patch.object(build, "PROJECT", self.project), patch.object(build, "run", side_effect=capture), \
             patch.object(build, "verify_arm64") as verify, \
             patch.object(build, "verify_macos_entitlements") as verify_entitlements:
            build.build_ipa(self.project / "app.ipa")
            build.build_dmg(self.project / "app.dmg")
            self.assertEqual([call.args[0] for call in verify.call_args_list], [ios_app, mac_app])
            verify_entitlements.assert_called_once_with(mac_app)
        self.assertEqual(commands[0], ["flutter", "build", "ios", "--release", "--no-codesign"])
        self.assertEqual(commands[2], ["flutter", "build", "macos", "--release"])
        self.assertEqual(commands[1][0], "ditto")
        self.assertEqual(commands[3][0], "hdiutil")
        self.assertEqual(commands[-1][1], "convert")
        self.assertEqual(commands[-1][commands[-1].index("-format") + 1], "UDZO")


if __name__ == "__main__":
    unittest.main()
