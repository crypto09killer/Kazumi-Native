"""Exercise the fast PR path and the post-merge summary."""
import os
from pathlib import Path
import subprocess
import textwrap
import unittest


class GateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.workflow = (Path(__file__).resolve().parents[2] / ".github/workflows/apple.yml").read_text()
        gate = cls.workflow.split("\n  gate:\n", 1)[1].split("\n  network:\n", 1)[0]
        cls.script = textwrap.dedent(gate.split("        run: |\n", 1)[1])

    def test_all_prs_have_the_unconditional_linux_check(self):
        triggers, jobs = self.workflow.split("\njobs:\n")
        self.assertIn("  pull_request:\n", triggers)
        self.assertIn("  merge_group:\n", triggers)
        self.assertNotIn("paths", triggers)
        plan = jobs.split("\n  core:\n")[0]
        self.assertIn("name: Documentation and validation", plan)
        self.assertIn("runs-on: ubuntu-latest", plan)
        self.assertNotIn("if:", plan)
        self.assertIn("python3 Scripts/CheckDocumentation.py", plan)
        self.assertIn("python3 -m unittest discover -s Scripts/CI", plan)

    def test_main_manual_and_tags_keep_swift_and_all_platforms(self):
        self.assertIn("push:\n    branches: [main]\n    tags:", self.workflow)
        core, apps = self.workflow.split("\n  apps:\n")
        self.assertIn("if: github.event_name == 'push' || github.event_name == 'workflow_dispatch'", core)
        self.assertIn("needs: core", apps)
        self.assertIn("target: [mac, phone, pad]", apps)

    def test_summary_requires_every_result(self):
        env = {"PATH": os.environ["PATH"], "GITHUB_STEP_SUMMARY": os.devnull,
               "PLAN": "success", "CORE": "success", "APPS": "success"}

        def passed(**changes):
            return subprocess.run(["bash", "-e", "-c", self.script],
                                  capture_output=True, env={**env, **changes}).returncode == 0

        self.assertTrue(passed())
        for field in ("PLAN", "CORE", "APPS"):
            for state in ("failure", "cancelled", "abandoned", "skipped", ""):
                with self.subTest(field=field, state=state):
                    self.assertFalse(passed(**{field: state}))
