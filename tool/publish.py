#!/usr/bin/env python3
"""Prepare a release commit locally and validate it in CI."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

from tool import build, remote_windows

PROJECT = build.PROJECT
NOTES_DIR = Path(".github/release-notes")
SUBJECT = re.compile(r"chore\(release\): v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\Z")


def git(*args, check=True):
    return subprocess.run(["git", *args], cwd=PROJECT, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=check)


def release_version():
    _, match = build.read_version()
    return ".".join(match.group(i) for i in (2, 3, 4))


def validate_release(tag):
    if not re.fullmatch(r"v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)", tag):
        raise ValueError("标签必须是 vX.Y.Z 稳定版格式。")
    if git("cat-file", "-t", f"refs/tags/{tag}").stdout.strip() != "tag":
        raise ValueError("发布标签必须是附注标签。")
    if git("rev-parse", f"refs/tags/{tag}^{{commit}}").stdout.strip() != git("rev-parse", "HEAD").stdout.strip():
        raise ValueError("发布标签没有指向当前提交。")
    subject = git("log", "-1", "--format=%s").stdout.strip()
    match = SUBJECT.fullmatch(subject)
    if not match:
        raise ValueError("当前提交不是发布提交。")
    version = ".".join(match.groups())
    if tag != f"v{version}" or version != release_version():
        raise ValueError("发布标签、提交与 pubspec.yaml 的版本不一致。")
    notes = PROJECT / NOTES_DIR / f"v{version}.md"
    if not notes.is_file() or not notes.read_text(encoding="utf-8").strip():
        raise ValueError("缺少本版本的更新日志。")
    return version


def make_notes(version):
    previous = git("describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", "HEAD", check=False)
    revision = f"{previous.stdout.strip()}..HEAD" if previous.returncode == 0 else "HEAD"
    result = git("log", "--format=%s", revision)
    subjects = [line.strip() for line in result.stdout.splitlines()
                if line.strip() and not SUBJECT.fullmatch(line.strip())]
    categories = {"新功能": [], "问题修复": [], "其他变更": []}
    for subject in subjects:
        match = re.match(r"^(feat|fix)(?:\([^)]*\))?!?:\s*(.+)$", subject, re.IGNORECASE)
        category = {"feat": "新功能", "fix": "问题修复"}.get(match.group(1).lower()) if match else None
        categories[category or "其他变更"].append(match.group(2) if match else subject)
    lines = [f"# v{version}", ""]
    for category, entries in categories.items():
        if entries:
            lines.extend([f"## {category}", "", *[f"- {entry}" for entry in entries], ""])
    if not subjects:
        lines.extend(["## 更新内容", "", "- 此版本没有新的提交记录。", ""])
    lines += ["## 安装说明", "", "- iOS IPA 未签名，需要使用有效证书和描述文件重新签名后安装。",
              "- macOS DMG 仅支持 Apple 芯片，未使用开发者证书签名或公证，系统可能阻止打开。",
              "- Windows 安装包仅支持 x64，未使用代码签名证书签名。",
              ""]
    return "\n".join(lines)


def review_notes(notes_text):
    with tempfile.TemporaryDirectory(prefix="rengar-release-") as temporary:
        draft = Path(temporary) / "release-notes.md"
        draft.write_text(notes_text, encoding="utf-8")
        while True:
            print("\n更新日志预览：\n")
            print(draft.read_text(encoding="utf-8"))
            choice = input("确认日志并创建发布提交？[y] 确认 / [e] 编辑 / [n] 取消：").strip().lower()
            if choice == "n":
                raise ValueError("已取消发布，版本和工作区未修改。")
            if choice == "e":
                editor = os.environ.get("VISUAL") or os.environ.get("EDITOR") or git("var", "GIT_EDITOR").stdout.strip()
                subprocess.run([*shlex.split(editor), str(draft)], cwd=PROJECT, check=True)
            elif choice == "y":
                result = draft.read_text(encoding="utf-8")
                if result.strip():
                    return result
                print("更新日志不能为空。")
            else:
                print("请输入 y、e 或 n。")


PACKAGES = {
    "ios": "ios-arm-64.ipa",
    "macos": "macos-arm-64.dmg",
    "android": "android-arm64.apk",
    "windows": "windows-x64-setup.exe",
}


def windows_host():
    host = git("config", "--local", "--get", "rengar.windowsHost", check=False).stdout.strip()
    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*(?:@[a-zA-Z0-9_][a-zA-Z0-9_.-]*)?", host):
        raise ValueError("请先配置 Windows SSH 主机：git config --local rengar.windowsHost 用户名@主机")
    return host


def check_local(local):
    if sys.platform != "darwin" and any(key in local for key in ("ios", "macos")):
        raise ValueError("本地 Apple 构建需要 macOS。")
    if "windows" in local and sys.platform != "win32":
        build.run(["ssh", *remote_windows.OPTIONS, windows_host(), "hostname"])


def select_platforms():
    local = []
    for platform in PACKAGES:
        location = "局域网 SSH" if platform == "windows" and sys.platform != "win32" else "本地"
        while True:
            choice = input(f"{platform} 构建位置 [1] GitHub 云端（默认） / [2] {location}：").strip()
            if choice in ("", "1"):
                break
            if choice == "2":
                if platform in ("ios", "macos") and sys.platform != "darwin":
                    print("本地 Apple 构建需要 macOS。")
                    continue
                local.append(platform)
                break
            print("请输入 1 或 2。")
    return local


def choose_local(all_local=False):
    local = list(PACKAGES) if all_local else select_platforms()
    if local:
        check_local(local)
        print("确认发版后，本地安装包会上传至 GitHub Release 草稿，推送标签后才会公开发布。")
        if not shutil.which("gh"):
            raise ValueError("本地发版需要 GitHub CLI，请安装 gh 并运行 gh auth login。")
        build.run(["gh", "auth", "status"])
    return local


def package_name(version, platform):
    return f"RengarMusic-{version}-{PACKAGES[platform]}"


def checksum(path):
    if not path.is_file() or not path.stat().st_size:
        raise ValueError(f"缺少有效安装包：{path}")
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build_local(version, local):
    remote = "windows" in local and sys.platform != "win32"
    if not remote or len(local) > 1:
        build.run(["flutter", "pub", "get", "--enforce-lockfile"])
    packages = {}
    for platform in local:
        path = PROJECT / "build/installPackages" / package_name(version, platform)
        if remote and platform == "windows":
            remote_windows.build_installer(windows_host(), path, checksum)
        else:
            args = (["tool.build", "--ci", "--platform", platform] if platform in ("ios", "macos")
                    else [f"tool.build_{platform}"])
            build.run([sys.executable, "-m", *args])
        packages[platform] = checksum(path)
    return packages


def local_hashes(tag):
    body = git("for-each-ref", "--format=%(contents)", f"refs/tags/{tag}").stdout
    result = {}
    for line in body.splitlines():
        if line.startswith("Local-package:"):
            match = re.fullmatch(r"Local-package: (\w+) ([0-9a-f]{64})", line)
            if not match or match[1] not in PACKAGES or match[1] in result:
                raise ValueError("本地安装包标签信息无效。")
            result[match[1]] = match[2]
    return result


def collect_packages(tag, directory):
    version = validate_release(tag)
    local = local_hashes(tag)
    directory.mkdir(exist_ok=True)
    for platform in PACKAGES:
        path = directory / package_name(version, platform)
        if platform in local:
            build.run(["gh", "release", "download", tag, "--pattern", path.name, "--dir", str(directory)])
        digest = checksum(path)
        if platform in local and digest != local[platform]:
            raise ValueError(f"本地安装包校验失败：{path}")


def finish_release(version, local):
    tag = f"v{version}"
    message = f"Release {tag}"
    if local:
        hashes = build_local(version, local)
        if git("status", "--porcelain").stdout:
            raise ValueError("构建后工作区有变动，请检查后重试。")
        message += "\n\n" + "\n".join(f"Local-package: {key} {value}" for key, value in hashes.items())
    try:
        git("tag", "-a", tag, "-m", message)
    except subprocess.CalledProcessError as error:
        raise ValueError("发布提交已创建，但创建标签失败，请检查 Git 状态。\n" + error.stderr.strip()) from error
    if local:
        files = [str(PROJECT / "build/installPackages" / package_name(version, key)) for key in local]
        print("若上传失败，请检查 GitHub 草稿，补齐本地安装包后再推送标签。")
        # The release tag is still local. GitHub resolves the pushed tag when the draft is published.
        target = subprocess.check_output(["gh", "repo", "view", "--json", "defaultBranchRef",
                                          "--jq", ".defaultBranchRef.name"], cwd=PROJECT, text=True).strip()
        build.run(["gh", "release", "create", tag, "--draft", "--target", target, "--title", tag,
                   "--notes-file", str(NOTES_DIR / f"{tag}.md"), *files])
    print(f"已创建发布提交和附注标签 {tag}。请运行 git push --follow-tags 触发自动发布。")


def prepare(all_local=False):
    if git("status", "--porcelain", "--untracked-files=normal").stdout:
        raise ValueError("工作区有未提交或未跟踪的文件，请先检查并提交或暂存到其他位置，再运行 publish。")
    branch = git("branch", "--show-current").stdout.strip()
    if not branch:
        raise ValueError("当前处于游离 HEAD 状态，请先切换到发布分支。")
    upstream = git("rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}", check=False)
    if upstream.returncode != 0:
        raise ValueError("当前分支没有上游分支，请先配置推送目标。")
    contents, match = build.read_version()
    major, minor, patch, number = map(int, match.group(2, 3, 4, 5))
    print(f"当前版本：{major}.{minor}.{patch}")
    print("  1. 补丁版本  2. 次版本  3. 主版本")
    versions = {"1": (major, minor, patch + 1), "2": (major, minor + 1, 0), "3": (major + 1, 0, 0)}
    while True:
        choice = input("请选择发布版本 [1-3]：").strip()
        if choice in versions:
            break
        print("请输入 1 到 3 之间的编号。")
    version = ".".join(map(str, versions[choice]))
    tag = f"v{version}"
    if git("rev-parse", "-q", "--verify", f"refs/tags/{tag}", check=False).returncode == 0:
        raise ValueError(f"本地标签 {tag} 已存在，请先同步并检查版本。")
    notes = PROJECT / NOTES_DIR / f"{tag}.md"
    if notes.exists():
        raise ValueError(f"更新日志 {notes} 已存在，无法覆盖。")
    local = choose_local(all_local)
    notes_text = review_notes(make_notes(version))
    updated = contents[:match.start()] + match.group(1) + f"{version}+{number + 1}" + match.group(6) + contents[match.end():]
    notes.parent.mkdir(parents=True, exist_ok=True)
    notes.write_text(notes_text, encoding="utf-8")
    build.PUBSPEC.write_text(updated, encoding="utf-8")
    git("add", "--", "pubspec.yaml", str(NOTES_DIR / f"{tag}.md"))
    try:
        git("commit", "-m", f"chore(release): {tag}")
    except subprocess.CalledProcessError as error:
        raise ValueError("发布提交失败；版本和日志文件已保留，请检查 Git 状态。\n" + error.stderr.strip()) from error
    if local:
        print("若本地构建失败，修复环境后运行 uv run publish --resume " + " ".join(local))
    finish_release(version, local)


def main():
    parser = argparse.ArgumentParser(description="准备 GitHub 发布提交")
    commands = parser.add_mutually_exclusive_group()
    commands.add_argument("--all-local", action="store_true", help="四端本地发版，Windows 通过 SSH 构建")
    commands.add_argument("--build-only", action="store_true", help="只构建当前版本四端安装包，不提交或上传")
    commands.add_argument("--resume", nargs="+", choices=PACKAGES, help="从未打标签的发布提交重试本地构建")
    commands.add_argument("--collect", metavar="TAG", help="收集和校验四端安装包（CI）")
    commands.add_argument("--check-release", metavar="TAG", help="验证发布标签和当前提交并输出版本（供 CI 使用）")
    args = parser.parse_args()
    try:
        if args.check_release:
            print(validate_release(args.check_release))
            if os.environ.get("GITHUB_OUTPUT"):
                with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
                    print("local=" + ",".join(local_hashes(args.check_release)), file=output)
        elif args.collect:
            collect_packages(args.collect, PROJECT / "packages")
        elif args.build_only:
            if git("status", "--porcelain", "--", *remote_windows.SOURCES).stdout:
                raise ValueError("Windows 使用当前提交，请先提交或收起 Windows 构建输入的改动。")
            check_local(PACKAGES)
            build_local(release_version(), list(PACKAGES))
            print(f"四端打包完成：{PROJECT / 'build/installPackages'}")
        elif args.resume:
            version = release_version()
            if (git("status", "--porcelain").stdout or
                    git("log", "-1", "--format=%s").stdout.strip() != f"chore(release): v{version}" or
                    git("rev-parse", "-q", "--verify", f"refs/tags/v{version}", check=False).returncode == 0):
                raise ValueError("重试需要干净的工作区和未打标签的发布提交。")
            finish_release(version, args.resume)
        else:
            prepare(args.all_local)
        return 0
    except (EOFError, KeyboardInterrupt):
        print("\n已取消发布。", file=sys.stderr)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f"无法准备发布：{error}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
