from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from upgrade import BUNDLE, saved, validate_app


class UpgradeTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def test_version_platform_identifier_and_debug_library_must_all_match(self):
        path = self.root / "Info.plist"
        info = {"CFBundleIdentifier": BUNDLE, "DTPlatformName": "iphonesimulator",
                "CFBundleShortVersionString": "1.4.3", "CFBundleVersion": "24"}
        path.write_bytes(plistlib.dumps(info))
        with self.assertRaises(ValueError):
            validate_app(self.root, "1.4.3", "24")
        (self.root / "Kazumi.debug.dylib").touch()
        with patch("builtins.print"):
            validate_app(self.root, "1.4.3", "24")
        for key, value in (("CFBundleIdentifier", "other.app"), ("DTPlatformName", "iphoneos"),
                           ("CFBundleShortVersionString", "1.4.4"), ("CFBundleVersion", "25")):
            with self.subTest(field=key), self.assertRaises(ValueError):
                path.write_bytes(plistlib.dumps({**info, key: value}))
                validate_app(self.root, "1.4.3", "24")

    def test_saved_reports_the_specific_fixture_mismatch(self):
        entry = {"shelf": 3, "files": {"1": {}, "2": {}}, "progress": {"1": {"elapsed": 12}}}
        for change, reason in (
            ({"shelf": 2}, "追番状态"),
            ({"files": {"1": {}}}, "2 条视频记录，实际为 1"),
            ({"progress": {}}, "第 1 集进度缺失"),
            ({"progress": {"1": {"elapsed": float("nan")}}}, "第 1 集进度缺失或无效"),
            ({"progress": {"1": {"elapsed": 11.99}}}, "第 1 集进度应至少为 12 秒，实际为 11.99 秒"),
            ({}, "视频副本"),  # Exactly 12 seconds passes the history check.
        ):
            library = (self.root, {"show": {**entry, **change}})
            with self.subTest(change=change), patch("upgrade.library", return_value=library):
                with self.assertRaises(ValueError) as error:
                    saved("device", "example")
                self.assertIn(reason, str(error.exception))

    def test_identical_names_do_not_hide_data_loss_or_changes(self):
        entry = {"shelf": 3, "files": {"1": {}, "2": {}}, "progress": {"1": {"elapsed": 17}}}
        for episode in ("one", "two"):
            media = self.root / "Media" / episode
            media.mkdir(parents=True)
            (media / "sample.mp4").write_bytes(episode.encode())
        with patch("upgrade.library", return_value=(self.root, {"show": entry})):
            before = saved("device", "example")
            movie = self.root / "Media/two/sample.mp4"
            movie.write_bytes(b"new")
            self.assertNotEqual(saved("device", "example"), before)
            entry["progress"]["1"]["elapsed"] = 0
            with self.assertRaisesRegex(ValueError, "进度"):
                saved("device", "example")
            entry["progress"]["1"]["elapsed"] = 17
            movie.unlink()
            with self.assertRaisesRegex(ValueError, "视频副本"):
                saved("device", "example")
