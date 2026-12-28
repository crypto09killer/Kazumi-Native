import unittest
import xml.etree.ElementTree as ET

from core_results import summarize
from results import validate


class ResultTests(unittest.TestCase):
    def test_empty_or_skipped_only_cannot_pass(self):
        for cases in ("", '<testcase name="activeRuleSamples()"><skipped/></testcase>',
                      '<testcase/><testcase name="regression()"><skipped/></testcase>',
                      '<testcase><failure/></testcase>'):
            with self.assertRaises(ValueError):
                summarize(ET.fromstring(f"<testsuite>{cases}</testsuite>"))

    def test_known_opt_in_test_is_not_counted_as_passed(self):
        result = summarize(ET.fromstring(
            '<testsuite><testcase/><testcase name="publicCatalog()"><skipped/></testcase></testsuite>'))
        self.assertIn("通过 1 项，跳过 1 项", result)

    def test_platform_requires_actual_passing_tests(self):
        for total, passed, skipped in ((0, 0, 0), (2, 1, 1), (2, 1, 0)):
            with self.assertRaises(ValueError):
                validate(dict(totalTestCount=total, passedTests=passed, skippedTests=skipped, result="Passed"))
