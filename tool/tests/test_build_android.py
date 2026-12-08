import tempfile
import unittest
import zipfile
from pathlib import Path

from tool.build_android import verify_arm64


def elf(machine=183):
    return b'\x7fELF\x02\x01' + bytes(12) + machine.to_bytes(2, 'little')


class VerifyAndroidApkTest(unittest.TestCase):
    def verify(self, libraries):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / 'app.apk'
            with zipfile.ZipFile(apk, 'w') as archive:
                for name, contents in libraries.items():
                    archive.writestr(name, contents)
            verify_arm64(apk)

    def test_accepts_arm64_libraries(self):
        self.verify({'lib/arm64-v8a/libflutter.so': elf(), 'lib/arm64-v8a/libapp.so': elf()})

    def test_rejects_other_abi_and_mismatched_binary(self):
        required = {'lib/arm64-v8a/libflutter.so': elf(), 'lib/arm64-v8a/libapp.so': elf()}
        for extra in ({'lib/x86_64/libother.so': elf(62)}, {'lib/arm64-v8a/libother.so': elf(62)}):
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                self.verify(required | extra)

    def test_rejects_missing_app_library(self):
        with self.assertRaises(ValueError):
            self.verify({'lib/arm64-v8a/libflutter.so': elf()})
