import os
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from results import mac_test_plan, test_command


class MacHostTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work = Path(folder.name)
        self.env = dict(GITHUB_ACTIONS="true", RUNNER_ENVIRONMENT="github-hosted", KAZUMI_MAC_XCTEST="1")
        self.path = self.work / "DerivedData/Build/Products/KazumiMac_macosx27.3-arm64.xctestrun"
        self.path.parent.mkdir(parents=True)
        self.plan = {"__xctestrun_metadata__": {}, "KazumiMacTests": {
            "TestHostPath": "__TESTROOT__/Debug/KazumiMac.app",
            "TestBundlePath": "__TESTHOST__/Contents/PlugIns/KazumiMacTests.xctest",
        }}
        self.path.write_bytes(plistlib.dumps(self.plan))

    def test_local_and_self_hosted_machines_never_launch_the_test_host(self):
        for environment in ({}, {"GITHUB_ACTIONS": "true"}, {**self.env, "KAZUMI_MAC_XCTEST": "0"},
                            {**self.env, "RUNNER_ENVIRONMENT": "self-hosted"}, {**self.env, "GITHUB_ACTIONS": ""}):
            with self.subTest(environment=environment), self.assertRaisesRegex(ValueError, "隔离"):
                mac_test_plan(self.work, environment)

    def test_reuses_the_only_build_without_foreground_ui(self):
        with patch.dict(os.environ, self.env):
            command = test_command("mac", "platform=macOS", self.work, "results.xcresult")
        self.assertIn(self.path, command)
        self.assertIn("test-without-building", command)
        self.assertNotIn("test", command)
        self.assertNotIn("-derivedDataPath", command)
        self.path.write_bytes(plistlib.dumps({**self.plan, "KazumiMacUITests": {}}))
        with self.assertRaisesRegex(ValueError, "前台"):
            mac_test_plan(self.work, self.env)
        self.path.unlink()
        with self.assertRaisesRegex(ValueError, "唯一"):
            mac_test_plan(self.work, self.env)
