#!/usr/bin/env python3
"""Prepare a release commit locally and validate it in CI."""

import argparse
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile

from tool import build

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


def prepare():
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
    print("  0. 当前版本  1. 补丁版本  2. 次版本  3. 主版本")
    while True:
        choice = input("请选择发布版本 [0-3]：").strip()
        if choice in ("0", "1", "2", "3"):
            break
        print("请输入 0 到 3 之间的编号。")
    versions = {"0": (major, minor, patch), "1": (major, minor, patch + 1), "2": (major, minor + 1, 0), "3": (major + 1, 0, 0)}
    version = ".".join(map(str, versions[choice]))
    tag = f"v{version}"
    if git("rev-parse", "-q", "--verify", f"refs/tags/{tag}", check=False).returncode == 0:
        raise ValueError(f"本地标签 {tag} 已存在，请先同步并检查版本。")
    notes = PROJECT / NOTES_DIR / f"{tag}.md"
    if notes.exists():
        raise ValueError(f"更新日志 {notes} 已存在，无法覆盖。")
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
    try:
        git("tag", "-a", tag, "-m", f"Release {tag}")
    except subprocess.CalledProcessError as error:
        raise ValueError(f"发布提交已创建，但创建标签失败；请检查后执行 git tag -a {tag} -m 'Release {tag}'。\n" + error.stderr.strip()) from error
    print(f"已创建发布提交和附注标签 {tag}，更新日志：{notes.relative_to(PROJECT)}")
    print(f"当前分支：{branch}。请运行 git push --follow-tags 推送提交和标签，触发自动发布。")


def main():
    parser = argparse.ArgumentParser(description="准备 GitHub 发布提交")
    parser.add_argument("--check-release", metavar="TAG", help="验证发布标签和当前提交并输出版本（供 CI 使用）")
    args = parser.parse_args()
    try:
        if args.check_release:
            print(validate_release(args.check_release))
        else:
            prepare()
        return 0
    except (EOFError, KeyboardInterrupt):
        print("\n已取消发布。", file=sys.stderr)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f"无法准备发布：{error}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
