import unittest
from scope import needs_apps


class ScopeTests(unittest.TestCase):
    def test_only_docs_can_skip_apps(self):
        self.assertFalse(needs_apps(["README.md", "Documentation/Archive/plan.md", "Documentation/Screenshots/home.png"]))
        for path in ["Core/Package.swift", "Core/Tests/example.swift", "KazumiMac/App.swift", "Info.plist",
                     ".github/workflows/apple.yml", "Scripts/CI/check.sh", "NOTICE.md", "THIRD_PARTY_LICENSES.md",
                     "Documentation/Build.swift", "Documentation/tool.sh", "unknown"]:
            with self.subTest(path=path):
                self.assertTrue(needs_apps(["Documentation/Guide.md", path]))
        self.assertTrue(needs_apps([]))
