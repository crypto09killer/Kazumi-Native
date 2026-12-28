"""Check tag lookups against a disposable Git repository with no remotes."""
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import release


class ReleaseRefs(unittest.TestCase):
    def setUp(self):
        root = TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.folder = Path(root.name)
        for context in (patch.object(release, "ROOT", self.folder), patch.dict(os.environ, GITHUB_ACTIONS="false")):
            context.start()
            self.addCleanup(context.stop)
        self.git("init", "-q")
        (self.folder / "Config").mkdir()
        (self.folder / release.VERSION_FILE).write_text(
            "MARKETING_VERSION = 1.2.3\nCURRENT_PROJECT_VERSION = 9\n", encoding="utf-8")
        self.git("add", "Config")
        self.git("commit", "-qm", "baseline")
        self.base = self.git("rev-parse", "HEAD")
        self.git("commit", "-qm", "candidate", "--allow-empty")
        self.head = self.git("rev-parse", "HEAD")

    def git(self, *args):
        return subprocess.check_output([
            "git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgSign=false", "-c", "tag.gpgSign=false", "-c", "core.hooksPath=/dev/null", *args,
        ], cwd=self.folder, text=True).strip()

    def test_rehearsal_requires_a_clean_tree_and_formal_build_requires_tag(self):
        self.assertTrue(release.resolve_plan("v1.2.3", True).rehearsal)
        with self.assertRaisesRegex(ValueError, "已有标签"):
            release.resolve_plan("v1.2.3", False)
        (self.folder / "uncommitted").touch()
        with self.assertRaisesRegex(ValueError, "未提交"):
            release.resolve_plan("v1.2.3", True)

    def test_platform_tags_may_differ_but_shared_tag_must_match_both(self):
        self.git("tag", "ios-v1.2.3", self.base)
        self.git("tag", "macos-v1.2.3", self.head)
        self.assertEqual(release.resolve_plan("macos-v1.2.3", False).platforms, ("macos",))
        with self.assertRaisesRegex(ValueError, "其他提交"):
            release.resolve_plan("ios-v1.2.3", True)
        self.git("tag", "-a", "v1.2.3", "-m", "shared")
        with self.assertRaisesRegex(ValueError, "源码冲突"):
            release.resolve_plan("v1.2.3", False)

    def test_actions_requires_the_exact_tag_and_commit_and_forbids_rehearsal(self):
        self.git("tag", "-a", "v1.2.3", "-m", "shared")
        event = dict(GITHUB_ACTIONS="true", GITHUB_REF="refs/tags/v1.2.3", GITHUB_SHA=self.head)
        with patch.dict(os.environ, event):
            self.assertEqual(release.resolve_plan("v1.2.3", False).commit, self.head)
            for changes in (dict(GITHUB_REF="refs/heads/v1.2.3"), dict(GITHUB_SHA=self.base), {}):
                with self.subTest(changes=changes), patch.dict(os.environ, changes), self.assertRaisesRegex(
                    ValueError, "Actions"
                ):
                    release.resolve_plan("v1.2.3", not changes)
