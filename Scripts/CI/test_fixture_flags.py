"""Detect a lost Debug launch option before paying for simulator jobs."""
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]


def fixture_options(*trees):
    return {name for tree in trees for path in (ROOT / tree).rglob("*.swift")
            for name in re.findall(r'"(-fixture[A-Za-z0-9_]+)"', path.read_text(encoding="utf-8"))}


class FixtureOptions(unittest.TestCase):
    def test_mobile_launch_options_have_app_handlers(self):
        requested = fixture_options("KazumiUITests")
        self.assertIn("-fixtureAdaptivePlayback", requested)
        self.assertFalse(requested - fixture_options("Kazumi"))

    def test_desktop_launch_options_have_app_handlers(self):
        requested = fixture_options("KazumiMacUITests")
        self.assertIn("-fixtureSources", requested)
        self.assertFalse(requested - fixture_options("Kazumi", "KazumiMac"))
