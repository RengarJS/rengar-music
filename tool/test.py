"""Run Flutter tests from the project root."""

from pathlib import Path
import subprocess
import sys


def main():
    root = Path(__file__).resolve().parent.parent
    return subprocess.call(["flutter", "test", *sys.argv[1:]], cwd=root)


if __name__ == "__main__":
    sys.exit(main())
