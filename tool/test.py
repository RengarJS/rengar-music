"""Run Flutter tests with the QuickJS native library available to the VM."""

import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.parse import urljoin, urlparse
from urllib.request import url2pathname


def main():
    root = Path(__file__).resolve().parent.parent
    env = os.environ.copy()
    if not env.get("LIBQUICKJSC_TEST_PATH"):
        config = root / ".dart_tool" / "package_config.json"
        if not config.exists():
            print("请先运行 flutter pub get，再运行测试。", file=sys.stderr)
            return 1
        packages = json.loads(config.read_text(encoding="utf-8"))["packages"]
        package = next((p for p in packages if p["name"] == "quickjs_engine"), None)
        if package is None:
            print("找不到 quickjs_engine，请先运行 flutter pub get。", file=sys.stderr)
            return 1
        uri = urljoin(config.parent.as_uri() + "/", package["rootUri"])
        parsed = urlparse(uri)
        if parsed.scheme != "file":
            print("无法定位 QuickJS，请设置 LIBQUICKJSC_TEST_PATH。", file=sys.stderr)
            return 1
        package_root = Path(url2pathname(parsed.path))
        name = ("quickjs_c_bridge_plugin.dll" if sys.platform == "win32" else
                "libquickjs_c_bridge_plugin.dylib" if sys.platform == "darwin" else
                "libquickjs_c_bridge_plugin.so")
        candidates = [package_root / "native" / "build" / name]
        if sys.platform == "darwin":
            candidates.append(package_root / "macos" / "Frameworks" / name)
        library = next((path for path in candidates if path.is_file()), None)
        if library is None:
            print("找不到 QuickJS 原生库，请先构建该库并设置 LIBQUICKJSC_TEST_PATH。", file=sys.stderr)
            return 1
        env["LIBQUICKJSC_TEST_PATH"] = str(library.resolve())
    return subprocess.call(["flutter", "test", *sys.argv[1:]], cwd=root, env=env)


if __name__ == "__main__":
    sys.exit(main())
