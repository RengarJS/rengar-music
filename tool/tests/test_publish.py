import io
from pathlib import Path
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

from tool import build, publish


class PublishTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.project = Path(self.temporary.name)
        self.pubspec = self.project / 'pubspec.yaml'
        self.pubspec.write_text('name: test\nversion: 0.2.9+7\n')
        self.git('init', '-b', 'main')
        self.git('config', 'user.name', 'Test')
        self.git('config', 'user.email', 'test@example.com')
        self.git('add', 'pubspec.yaml')
        self.git('commit', '-m', 'feat: initial feature')
        self.git('tag', 'v0.2.8')
        (self.project / 'feature').write_text('new')
        self.git('add', 'feature')
        self.git('commit', '-m', 'fix: improve playback')
        self.git('remote', 'add', 'origin', str(self.project))
        self.git('update-ref', 'refs/remotes/origin/main', 'HEAD')
        self.git('config', 'branch.main.remote', 'origin')
        self.git('config', 'branch.main.merge', 'refs/heads/main')

    def git(self, *args):
        return subprocess.run(['git', *args], cwd=self.project, check=True,
                              capture_output=True, text=True).stdout.strip()

    def run_publish(self, choice='1', confirmation='y'):
        with patch.object(publish, 'PROJECT', self.project), \
             patch.object(build, 'PUBSPEC', self.pubspec), \
             patch('builtins.input', side_effect=[choice, confirmation]), \
             patch.object(publish.sys, 'argv', ['publish']), \
             redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            return publish.main()

    def test_release_commit_and_changelog(self):
        self.assertEqual(self.run_publish(), 0)
        self.assertEqual(self.pubspec.read_text(), 'name: test\nversion: 0.2.10+8\n')
        self.assertEqual(self.git('log', '-1', '--format=%s'), 'chore(release): v0.2.10')
        notes = (self.project / '.github/release-notes/v0.2.10.md').read_text()
        self.assertIn('## 问题修复\n\n- improve playback', notes)
        self.assertNotIn('initial feature', notes)
        self.assertEqual(self.git('status', '--porcelain'), '')
        self.assertEqual(self.git('cat-file', '-t', 'refs/tags/v0.2.10'), 'tag')
        self.assertEqual(self.git('rev-parse', 'v0.2.10^{}'), self.git('rev-parse', 'HEAD'))
        with patch.object(publish, 'PROJECT', self.project), patch.object(build, 'PUBSPEC', self.pubspec):
            self.assertEqual(publish.validate_release('v0.2.10'), '0.2.10')

    def test_release_tag_is_sent_by_follow_tags(self):
        remote_parent = tempfile.TemporaryDirectory()
        self.addCleanup(remote_parent.cleanup)
        remote = Path(remote_parent.name) / 'remote.git'
        subprocess.run(['git', 'init', '--bare', str(remote)], check=True, capture_output=True)
        self.git('remote', 'set-url', 'origin', str(remote))
        self.assertEqual(self.run_publish(), 0)
        self.git('push', '--follow-tags', 'origin', 'main')
        remote_commit = subprocess.run(['git', '--git-dir', str(remote), 'rev-parse', 'v0.2.10^{}'],
                                       check=True, capture_output=True, text=True).stdout.strip()
        self.assertEqual(remote_commit, self.git('rev-parse', 'HEAD'))

    def test_cancelling_notes_review_does_not_change_worktree(self):
        self.assertEqual(self.run_publish(confirmation='n'), 1)
        self.assertEqual(self.pubspec.read_text(), 'name: test\nversion: 0.2.9+7\n')
        self.assertEqual(self.git('status', '--porcelain'), '')

    def test_reviewed_notes_can_be_edited(self):
        def edit(command, **kwargs):
            Path(command[-1]).write_text('我的发布说明\n')
        with patch.dict('os.environ', {'VISUAL': 'editor'}), \
             patch('builtins.input', side_effect=['e', 'y']), \
             patch.object(publish.subprocess, 'run', side_effect=edit), \
             redirect_stdout(io.StringIO()):
            self.assertEqual(publish.review_notes('草稿'), '我的发布说明\n')

    def test_dirty_worktree_is_untouched(self):
        (self.project / 'untracked').write_text('keep')
        self.assertEqual(self.run_publish(), 1)
        self.assertIn('0.2.9+7', self.pubspec.read_text())
        self.assertEqual((self.project / 'untracked').read_text(), 'keep')

    def test_rejects_existing_tag_and_mismatched_release(self):
        self.git('tag', 'v0.2.10')
        self.assertEqual(self.run_publish(), 1)
        self.assertIn('0.2.9+7', self.pubspec.read_text())
        self.git('tag', '-d', 'v0.2.10')
        self.assertEqual(self.run_publish(), 0)
        self.pubspec.write_text('version: 0.2.11+8\n')
        with patch.object(publish, 'PROJECT', self.project), patch.object(build, 'PUBSPEC', self.pubspec):
            with self.assertRaises(ValueError):
                publish.validate_release('v0.2.10')

    def test_validate_rejects_lightweight_or_wrong_version_tags(self):
        self.git('tag', 'v0.2.10')
        with patch.object(publish, 'PROJECT', self.project), patch.object(build, 'PUBSPEC', self.pubspec):
            with self.assertRaises(ValueError):
                publish.validate_release('v0.2.10')
        self.git('tag', '-d', 'v0.2.10')
        self.assertEqual(self.run_publish(), 0)
        self.git('tag', '-a', 'v0.2.11', '-m', 'wrong version')
        with patch.object(publish, 'PROJECT', self.project), patch.object(build, 'PUBSPEC', self.pubspec):
            with self.assertRaises(ValueError):
                publish.validate_release('v0.2.11')


if __name__ == '__main__':
    unittest.main()
