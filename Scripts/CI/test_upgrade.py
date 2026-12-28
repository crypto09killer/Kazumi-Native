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
