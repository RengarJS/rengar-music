"""Run Flutter tests from the project root."""

from pathlib import Path
import shutil
import subprocess
import sys


def main():
    root = Path(__file__).resolve().parent.parent
    flutter = shutil.which("flutter")
    if flutter is None:
        print("Flutter 不在 PATH 中，请先配置 Flutter 环境。", file=sys.stderr)
        return 127
    return subprocess.call([flutter, "test", *sys.argv[1:]], cwd=root)


if __name__ == "__main__":
    sys.exit(main())
