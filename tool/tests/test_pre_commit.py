import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


@unittest.skipUnless(os.name == 'posix' and shutil.which('bash') and shutil.which('git'), 'requires bash and git')
class PreCommitTest(unittest.TestCase):
    def test_only_staged_dart_files_are_analyzed(self):
        hook = Path(__file__).resolve().parents[2] / '.github' / 'hooks' / 'pre-commit'
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
            dart = root / 'dart'
            dart.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$LOG"\nexit "${DART_EXIT:-0}"\n')
            dart.chmod(0o755)
            env = {**os.environ, 'PATH': f'{root}:{os.environ["PATH"]}', 'LOG': str(root / 'log')}
            (root / 'staged file.dart').write_text('void main() {}')
            (root / 'other.dart').write_text('invalid')
            subprocess.run(['git', 'add', '--', 'staged file.dart'], cwd=root, check=True)

            def run_hook():
                return subprocess.run(['bash', str(hook)], cwd=root, env=env, capture_output=True)

            self.assertEqual(run_hook().returncode, 0)
            self.assertEqual((root / 'log').read_text().splitlines(),
                             ['analyze', '--fatal-infos', './staged file.dart'])
            env['DART_EXIT'] = '1'
            self.assertNotEqual(run_hook().returncode, 0)
            (root / 'staged file.dart').write_text('changed')
            self.assertNotEqual(run_hook().returncode, 0)
