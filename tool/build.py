#!/usr/bin/env python3
"""Build unsigned Apple release artifacts with an interactive version bump."""

import argparse
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

from tool.environment import dart_defines

PROJECT = Path(__file__).resolve().parent.parent
PUBSPEC = PROJECT / "pubspec.yaml"
VERSION_LINE = re.compile(
    r"^(version:[ \t]*)(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\+([1-9]\d*)([ \t]*(?:#.*)?)$",
    re.MULTILINE,
)


def read_version():
    contents = PUBSPEC.read_text(encoding="utf-8")
    matches = list(VERSION_LINE.finditer(contents))
    if len(matches) != 1:
        raise ValueError("pubspec.yaml 必须包含唯一的稳定版版本号，格式为 X.Y.Z+构建号。")
    return contents, matches[0]


def choose_version(major, minor, patch):
    choices = {
        "1": (major, minor, patch),
        "2": (major, minor, patch + 1),
        "3": (major, minor + 1, 0),
        "4": (major + 1, 0, 0),
    }
    print(f"当前版本：{major}.{minor}.{patch}")
    print("  1. 保持当前版本（重新打包）")
    print("  2. 补丁版本（兼容的问题修复）")
    print("  3. 次版本（向下兼容的新功能）")
    print("  4. 主版本（不兼容的变更）")
    while True:
        selection = input("请选择版本更新方式 [1-4]：").strip()
        if selection in choices:
            return choices[selection]
        print("请输入 1 到 4 之间的编号。")


def run(command, env=None):
    command = [str(part) for part in command]
    print("\n执行：" + " ".join(command), flush=True)
    executable = shutil.which(command[0]) if command else None
    executable_path = Path(executable or command[0]) if command else None
    if os.name == "nt" and executable_path and executable_path.suffix.lower() in {".bat", ".cmd"}:
        subprocess.run(
            subprocess.list2cmdline(command), cwd=PROJECT, env=env, check=True, shell=True
        )
    else:
        subprocess.run(command, cwd=PROJECT, env=env, check=True)


def verify_arm64(app):
    plist_path = app / "Info.plist"
    if not plist_path.is_file():
        plist_path = app / "Contents/Info.plist"
    with plist_path.open("rb") as stream:
        executable = plistlib.load(stream)["CFBundleExecutable"]
    if not isinstance(executable, str) or Path(executable).name != executable:
        raise ValueError(f"应用的可执行文件名称无效：{app}")
    binary = (app / executable if plist_path.parent == app
              else app / "Contents/MacOS" / executable)
    result = subprocess.run(["lipo", "-archs", str(binary)], cwd=PROJECT,
                            check=True, capture_output=True, text=True)
    if result.stdout.split() != ["arm64"]:
        raise ValueError(f"{binary} 不是纯 arm64 构建：{result.stdout.strip()}")


def verify_macos_entitlements(app):
    expected_path = PROJECT / "macos/Runner/Release.entitlements"
    with expected_path.open("rb") as stream:
        expected = plistlib.load(stream)
    result = subprocess.run(
        ["codesign", "-d", "--entitlements", ":-", str(app)],
        cwd=PROJECT,
        check=True,
        capture_output=True,
    )
    if not result.stdout.strip():
        raise ValueError(f"macOS 应用缺少签名权限（entitlements）：{app}")
    actual = plistlib.loads(result.stdout)
    missing = [key for key, value in expected.items() if actual.get(key) != value]
    if missing:
        raise ValueError(f"macOS 应用缺少必需的权限：{', '.join(missing)}")


def clear_output_dir(output_dir):
    if output_dir.is_symlink():
        raise ValueError(f"产物目录不能是符号链接：{output_dir}")
    output_dir.mkdir(parents=True, exist_ok=True)
    for item in output_dir.iterdir():
        if item.is_dir() and not item.is_symlink():
            shutil.rmtree(item)
        else:
            item.unlink()


def build_ipa(output):
    run(["flutter", "build", "ios", "--release", "--no-codesign", *dart_defines("prod")])
    app = PROJECT / "build/ios/iphoneos/Runner.app"
    if not app.is_dir():
        raise FileNotFoundError(f"找不到 iOS 构建产物：{app}")
    verify_arm64(app)
    with tempfile.TemporaryDirectory(prefix="rengar-ipa-") as temporary:
        payload = Path(temporary) / "Payload"
        payload.mkdir()
        shutil.copytree(app, payload / app.name, symlinks=True)
        run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(payload), str(output)])


def embed_updater(app):
    helper = app / "Contents/Helpers/RengarUpdater.app"
    binary = helper / "Contents/MacOS/RengarUpdater"
    binary.parent.mkdir(parents=True, exist_ok=True)
    with (helper / "Contents/Info.plist").open("wb") as stream:
        plistlib.dump({
            "CFBundleExecutable": binary.name,
            "CFBundleIdentifier": "com.RengarJS.RengarMusic.Updater",
            "CFBundlePackageType": "APPL",
            "CFBundleVersion": "2",
            "CFBundleDocumentTypes": [{
                "CFBundleTypeRole": "Viewer",
                "LSHandlerRank": "None",
                "LSItemContentTypes": ["com.apple.disk-image-udif"],
            }],
            "LSUIElement": True,
            "LSMinimumSystemVersion": "12.0",
        }, stream)
    run(["xcrun", "--sdk", "macosx", "swiftc", "-parse-as-library", "-O",
         "-target", "arm64-apple-macos12", "macos/Updater.swift", "-o", str(binary)])
    run(["codesign", "--force", "--sign", "-", str(helper)])
    run(["codesign", "--force", "--sign", "-", "--entitlements",
         "macos/Runner/Release.entitlements", str(app)])
    run(["codesign", "--verify", "--deep", "--strict", str(app)])
    verify_macos_entitlements(app)


def build_dmg(output):
    # Xcode treats this file as the highest-priority build settings override.
    with tempfile.TemporaryDirectory(prefix="rengar-macos-") as temporary:
        temporary = Path(temporary)
        config = temporary / "adhoc.xcconfig"
        config.write_text(
            "CODE_SIGN_STYLE = Manual\n"
            "CODE_SIGN_IDENTITY = -\n"
            "DEVELOPMENT_TEAM =\n"
            "PROVISIONING_PROFILE_SPECIFIER =\n"
            "ARCHS = arm64\n"
            "ONLY_ACTIVE_ARCH = NO\n",
            encoding="utf-8",
        )
        env = os.environ.copy()
        env["XCODE_XCCONFIG_FILE"] = str(config)
        env["FLUTTER_MACOS_ARM64_ONLY"] = "true"
        run(["flutter", "build", "macos", "--release", *dart_defines("prod")], env=env)
        app_name_file = PROJECT / "macos/Flutter/ephemeral/.app_filename"
        app_name = app_name_file.read_text(encoding="utf-8").strip()
        if Path(app_name).name != app_name or not app_name.endswith(".app"):
            raise ValueError("无法确定 macOS 应用名称。")
        app = PROJECT / "build/macos/Build/Products/Release" / app_name
        if not app.is_dir():
            raise FileNotFoundError(f"找不到 macOS 构建产物：{app}")
        verify_arm64(app)
        verify_macos_entitlements(app)
        staging = temporary / "dmg"
        staging.mkdir()
        shutil.copytree(app, staging / app.name, symlinks=True)
        embed_updater(staging / app.name)
        (staging / "Applications").symlink_to("/Applications")
        shutil.copy(PROJECT / "tool/打不开点我.command", staging)
        background = staging / ".background"
        background.mkdir()
        shutil.copyfile(PROJECT / "assets/macos/dmg-background.png",
                        background / "background.png")
        writable_image = temporary / "RengarMusic-rw.dmg"
        mountpoint = temporary / "mounted"
        mountpoint.mkdir()
        run(["hdiutil", "create", "-volname", f"RengarMusic-{uuid.uuid4().hex[:8]}", "-srcfolder", str(staging),
             "-format", "UDRW", str(writable_image)])
        run(["hdiutil", "attach", "-readwrite", "-noverify", "-noautoopen",
             "-mountpoint", str(mountpoint), str(writable_image)])
        try:
            configure_dmg_finder_window(mountpoint, app.name)
            run(["diskutil", "rename", str(mountpoint), "RengarMusic"])
        finally:
            run(["hdiutil", "detach", "-quiet", str(mountpoint)])
        run(["hdiutil", "convert", str(writable_image), "-format", "UDZO",
             "-imagekey", "zlib-level=9", "-o", str(output)])


def configure_dmg_finder_window(volume_root, app_name):
    """Store the standard drag-to-Applications layout in the image's .DS_Store."""
    script = f'''tell application "Finder"
  set dmgFolder to (POSIX file {apple_script_string(str(volume_root))}) as alias
  open dmgFolder
  delay 1
  set dmgWindow to front Finder window
  if (POSIX path of (target of dmgWindow as alias)) is not (POSIX path of dmgFolder) then error "Finder 窗口路径不匹配"
  set current view of dmgWindow to icon view
  set toolbar visible of dmgWindow to false
  set statusbar visible of dmgWindow to false
  set bounds of dmgWindow to {{100, 100, 820, 560}}
  set viewOptions to icon view options of dmgWindow
  set arrangement of viewOptions to not arranged
  set icon size of viewOptions to 96
  set background picture of viewOptions to POSIX file {apple_script_string(str(volume_root / ".background" / "background.png"))}
  set position of item {apple_script_string(app_name)} of dmgWindow to {{180, 180}}
  set position of item "Applications" of dmgWindow to {{540, 180}}
  set position of item "打不开点我.command" of dmgWindow to {{360, 350}}
  update dmgFolder without registering applications
  delay 2
  close dmgWindow
  delay 2
end tell
'''
    run(["osascript", "-e", script])
    if not (volume_root / ".DS_Store").is_file():
        raise ValueError("Finder 未保存 DMG 布局。")


def apple_script_string(value):
    """Quote a Python string as an AppleScript string literal."""
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    parser = argparse.ArgumentParser(description="构建未签名 IPA 和 DMG")
    parser.add_argument("--ci", action="store_true", help="使用现有版本非交互式构建")
    parser.add_argument("--platform", choices=("ios", "macos"), help="仅构建指定的 Apple 平台")
    args = parser.parse_args()
    if sys.platform != "darwin":
        print("IPA 和 DMG 构建需要 macOS 和 Xcode。", file=sys.stderr)
        return 1
    missing = [command for command in ("flutter", "xcodebuild", "codesign", "ditto", "hdiutil", "lipo")
               if shutil.which(command) is None]
    if missing:
        print("缺少构建工具：" + ", ".join(missing), file=sys.stderr)
        return 1
    version_updated = False
    try:
        contents, match = read_version()
        major, minor, patch, build_number = map(int, match.group(2, 3, 4, 5))
        if not args.ci:
            major, minor, patch = choose_version(major, minor, patch)
        version = f"{major}.{minor}.{patch}"
        if not args.ci:
            build_number += 1
        output_dir = PROJECT / "build/installPackages"
        if args.ci:
            if output_dir.is_symlink():
                raise ValueError(f"产物目录不能是符号链接：{output_dir}")
            output_dir.mkdir(parents=True, exist_ok=True)
        else:
            clear_output_dir(output_dir)
        if not args.ci:
            release = f"{version}+{build_number}"
            updated = contents[:match.start()] + match.group(1) + release + match.group(6) + contents[match.end():]
            PUBSPEC.write_text(updated, encoding="utf-8")
            version_updated = True
            print(f"版本已更新为 {release}；即使打包失败也会保留此版本。", flush=True)
        else:
            print(f"使用现有版本 {version}+{build_number} 构建。", flush=True)
        failures = []
        for name, platform, builder, extension in (("iOS", "ios", build_ipa, "ipa"),
                                                    ("macOS", "macos", build_dmg, "dmg")):
            if args.platform and platform != args.platform:
                continue
            output = output_dir / f"RengarMusic-{version}-{platform}-arm-64.{extension}"
            try:
                output.unlink(missing_ok=True)
                builder(output)
                if not output.is_file():
                    raise FileNotFoundError(f"未生成产物：{output}")
                print(f"{name} 打包完成：{output}", flush=True)
            except (OSError, ValueError, subprocess.CalledProcessError) as error:
                output.unlink(missing_ok=True)
                failures.append(name)
                print(f"{name} 打包失败：{error}", file=sys.stderr, flush=True)
        if failures:
            print("打包失败的平台：" + "、".join(failures), file=sys.stderr)
            return 1
        return 0
    except (EOFError, KeyboardInterrupt):
        message = "已取消打包，已更新的版本会保留。" if version_updated else "已取消打包，版本未更新。"
        print("\n" + message, file=sys.stderr)
        return 1
    except (OSError, ValueError) as error:
        print(f"无法开始打包：{error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
