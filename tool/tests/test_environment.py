import tempfile
import unittest
from pathlib import Path

from tool.environment import dart_defines


class EnvironmentTest(unittest.TestCase):
    def test_private_files_and_defaults(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'env').mkdir()
            self.assertEqual(dart_defines('dev', root), [])
            self.assertEqual(dart_defines('prod', root), [])
            (root / 'env' / '.env.example').touch()
            self.assertEqual(dart_defines('dev', root), ['--dart-define-from-file=env/.env.example'])
            self.assertEqual(dart_defines('prod', root), [])
            for name in ('dev', 'prod'):
                (root / 'env' / f'.env.{name}').touch()
                self.assertEqual(dart_defines(name, root), [f'--dart-define-from-file=env/.env.{name}'])
