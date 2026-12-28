"""Execute the exact no-checkout shell step used by the required check."""
import os
from pathlib import Path
import subprocess
import textwrap
import unittest


class GateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        workflow = (Path(__file__).resolve().parents[2] / ".github/workflows/apple.yml").read_text()
        gate = workflow.split("\n  gate:\n", 1)[1].split("\n  network:\n", 1)[0]
        cls.script = textwrap.dedent(gate.split("        run: |\n", 1)[1])

    def gate(self, plan="success", required="true", core="success", apps="success"):
        result = subprocess.run(
            ["bash", "-e", "-c", self.script], capture_output=True, text=True,
            env={"PATH": os.environ["PATH"], "GITHUB_STEP_SUMMARY": os.devnull, "PLAN": plan,
                 "REQUIRED": required, "CORE": core, "APPS": apps})
        return result.returncode == 0

    def test_code_needs_all_three_checks(self):
        self.assertTrue(self.gate())
        for field in ("plan", "core", "apps"):
            for state in ("failure", "cancelled", "skipped", ""):
                with self.subTest(field=field, state=state):
                    self.assertFalse(self.gate(**{field: state}))

    def test_documentation_requires_a_successful_plan_and_both_explicit_skips(self):
        self.assertTrue(self.gate("success", "false", "skipped", "skipped"))
        for plan, flag, core, apps in (
            ("failure", "false", "skipped", "skipped"),
            ("success", "", "skipped", "skipped"),
            ("success", "false", "failure", "skipped"),
            ("success", "false", "skipped", "cancelled"),
            ("success", "false", "skipped", ""),
            ("success", "false", "success", "success"),
        ):
            with self.subTest(plan=plan, flag=flag, core=core, apps=apps):
                self.assertFalse(self.gate(plan, flag, core, apps))
