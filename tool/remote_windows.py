"""Build the committed Windows sources on a Windows OpenSSH host (cmd.exe)."""

from pathlib import Path
import subprocess
import tempfile
import uuid

from tool.build import PROJECT

SOURCES = (".metadata", "pubspec.yaml", "pubspec.lock", "assets", "lib", "native",
           "hook", "windows", "tool/__init__.py", "tool/build.py", "tool/build_windows.py",
           "tool/environment.py")
OPTIONS = ["-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=10"]


def build_installer(host, output, checksum):
    ssh = ["ssh", *OPTIONS, host]
    directory = "RMW-" + uuid.uuid4().hex[:12]
    installer = f"{directory}/build/installPackages/{output.name}"
    output.parent.mkdir(parents=True, exist_ok=True)
    print(f"Windows SSH 构建：{host} / {directory}", flush=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as work:
        archive = Path(work) / "source.tar"
        subprocess.run(["git", "archive", "--format=tar", "-o", archive, "HEAD", *SOURCES],
                       cwd=PROJECT, check=True)
        subprocess.run([*ssh, f"mkdir {directory}"], check=True)
        try:
            with archive.open("rb") as source:
                subprocess.run([*ssh, f"cd {directory} && tar -xf - && chcp 65001 >nul && "
                                "call flutter pub get --enforce-lockfile && python -m tool.build_windows"],
                               stdin=source, check=True)
            expected = subprocess.check_output(
                [*ssh, f'powershell -NoProfile -Command "(Get-FileHash {installer} -Algorithm SHA256).Hash"'],
                text=True).strip().lower()
            downloaded = Path(work) / output.name
            subprocess.run(["scp", *OPTIONS, f"{host}:{installer}", downloaded], check=True)
            if checksum(downloaded) != expected:
                raise ValueError("Windows 安装包 SHA-256 校验失败，已保留原文件。")
            downloaded.replace(output)
        finally:
            if subprocess.call([*ssh, f'''python -c "import shutil; shutil.rmtree('{directory}')"''']):
                print(f"请检查 Windows 临时目录：{directory}")
