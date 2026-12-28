import stat
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile, ZipInfo

from release_policy import Plan, parse_tag, read_version, validate_previous, validate_zip


class TagTests(unittest.TestCase):
    def test_upgrade_baseline(self):
        validate_previous("0.2.9", "9", "0.2.10", "10")
        validate_previous("0.2.10", "9", "0.2.10", "10")
        for version, build in (("0.2.11", "8"), ("0.2", "9"), ("1.0.0", "1"),
                               ("0.2.9", "10"), ("0.2.9", "11"), ("0.2.9", "09")):
            with self.subTest(version=version, build=build), self.assertRaises(ValueError):
                validate_previous(version, build, "0.2.10", "10")

    def test_platforms_and_shared_tags(self):
        for tag, version, expected in (
            ("v0.0.0", "0.0.0", ("ios", "macos")),
            ("v10.20.300", "10.20.300", ("ios", "macos")),
            ("ios-v1.10.2", "1.10.2", ("ios",)),
            ("macos-v0.1.0", "0.1.0", ("macos",)),
        ):
            with self.subTest(tag=tag):
                self.assertEqual(parse_tag(tag, version), expected)

    def test_exact_version_and_prefix(self):
        for tag in ("", "1.2.3", "ios-1.2.3", "MACOS-v1.2.3", "ios-macos-v1.2.3", "v1.2.30",
                    "v1.2.3+build1", "ios-v1.2.3-beta.1", "v1.2.3\n", " v1.2.3", "v1.2.３", "macos/v1.2.3"):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                parse_tag(tag, "1.2.3")
        for version in ("01.2.3", "1.02.3", "1.2.03", "1.2", "1.2.3.4", "1.2.３", "١.2.3", "1.2.3\n"):
            with self.subTest(version=version), self.assertRaises(ValueError):
                parse_tag("v" + version, version)


class ArtifactTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.plan = Plan("v0.2.5", "0.2.5", "9", "a" * 40, True)

    def test_private_build_metadata_is_rejected_without_echoing_its_value(self):
        from bundles import check_build_paths
        binary = self.folder / "Kazumi"
        binary.write_bytes(b"GET /v0/users/sample/collections")
        check_build_paths(binary)
        for encoding in ("utf-8", "utf-16-le", "utf-16-be"):
            binary.write_bytes(b"Mach-O" + "/Users/ExampleAccount/Build/Objects/main.o".encode(encoding))
            with self.subTest(encoding=encoding), self.assertRaises(ValueError) as error:
                check_build_paths(binary)
            self.assertNotIn("ExampleAccount", str(error.exception))

    def test_mac_binary_requires_only_apple_silicon(self):
        from bundles import check_architectures
        from unittest.mock import patch
        executable = self.folder / "Kazumi"
        with patch("bundles.output", side_effect=["arm64", "platform MACOS\nminos 26.0"]):
            check_architectures(executable, "macos")
        for archs in ("x86_64", "x86_64 arm64", "arm64e", ""):
            with self.subTest(archs=archs), patch("bundles.output", return_value=archs), self.assertRaisesRegex(
                ValueError, "架构不匹配"
            ):
                check_architectures(executable, "macos")

    def test_xcconfig_is_unambiguous(self):
        path = self.folder / "Versions.xcconfig"
        good = "MARKETING_VERSION = 0.2.5\nCURRENT_PROJECT_VERSION = 9\n"
        path.write_text(good)
        self.assertEqual(read_version(path), ("0.2.5", "9"))
        for invalid in (good * 2, good[:-2] + "09", good[:-2] + "0", good[:-2],
                        good + "MARKETING_VERSION[sdk=iphoneos*] = 0.2.6"):
            path.write_text(invalid)
            with self.assertRaises(ValueError):
                read_version(path)

    def test_filename_is_bound_to_commit_platform_and_signing(self):
        self.assertEqual(self.plan.filename("ios", "ipa"), "Kazumi-iOS-iPadOS-0.2.5-build9-aaaaaaaaaaaa-Unsigned.ipa")
        self.assertEqual(self.plan.filename("macos", "dmg"), "Kazumi-macOS-arm64-0.2.5-build9-aaaaaaaaaaaa-AdHoc.dmg")
        with self.assertRaises(ValueError):
            self.plan.filename("macos", "ipa")
        ios = Plan("ios-v0.2.5", "0.2.5", "9", self.plan.commit, True)
        with self.assertRaises(ValueError):
            ios.filename("macos", "dmg")
        with self.assertRaises(ValueError):
            Plan("v0.2.5", "0.2.5", "9", "abcdef", False)

    def test_rejects_wrong_version_platform_architecture_family_and_source(self):
        info = {"CFBundleIdentifier": "app.kazuminative.viewer", "CFBundleShortVersionString": "0.2.5",
                "CFBundleVersion": "9", "CFBundleExecutable": "Kazumi", "KazumiSourceCommit": self.plan.commit,
                "DTPlatformName": "iphoneos", "MinimumOSVersion": "27.0", "UIDeviceFamily": [1, 2]}
        self.plan.validate_info("ios", info)
        for key, wrong in (("CFBundleVersion", 9), ("CFBundleShortVersionString", "0.2.4"),
                           ("DTPlatformName", "iphonesimulator"), ("MinimumOSVersion", "26.0"),
                           ("UIDeviceFamily", [1]), ("KazumiSourceCommit", "b" * 40)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.plan.validate_info("ios", {**info, key: wrong})

    def test_rejects_unexpected_zip_roots_links_and_collisions(self):
        archive = self.folder / "bundle.zip"
        for name in ("Other/a", "../bad", "/A/b", "A/../B", "A//B", "A/b", "A/link"):
            with ZipFile(archive, "w") as z:
                z.writestr("A/B", "ok")
                item = ZipInfo(name)
                if name == "A/link":
                    item.external_attr = (stat.S_IFLNK | 0o777) << 16
                z.writestr(item, "outside")
            with self.subTest(name=name), self.assertRaises(ValueError):
                validate_zip(archive, "A")


class InventoryTests(unittest.TestCase):
    def setUp(self):
        from release import checksums, descriptions
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.plan = Plan("v0.2.5", "0.2.5", "9", "e" * 40, True)
        for _, name in self.plan.packages():
            (self.folder / name).write_bytes(b"package")
        (self.folder / self.plan.source).write_bytes(b"source")
        for name, content in descriptions(self.plan, self.folder).items():
            (self.folder / name).write_text(content, encoding="utf-8")
        self.names = [file.name for file in self.folder.iterdir()]
        (self.folder / "SHA256SUMS.txt").write_text(checksums(self.names, self.folder))

    def test_mac_package_name_notes_and_manifest_agree(self):
        mac = [row for row in self.plan.metadata(self.folder)["packages"] if row["platform"] == "macOS"]
        self.assertEqual(len(mac), 2)
        for row in mac:
            self.assertEqual(row["architectures"], ["arm64"])
            self.assertIn("-macOS-arm64-", row["file"])
        self.assertIn("仅支持 Apple 芯片（arm64）", (self.folder / "ReleaseNotes.md").read_text())

    def test_tampering_even_with_recomputed_sums(self):
        from release import check_inventory, checksums
        check_inventory(self.plan, self.folder)
        ipa = self.folder / self.plan.filename("ios", "ipa")
        ipa.write_bytes(b"modified")
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            check_inventory(self.plan, self.folder)
        (self.folder / "SHA256SUMS.txt").write_text(checksums(self.names, self.folder))
        with self.assertRaisesRegex(ValueError, "元数据"):
            check_inventory(self.plan, self.folder)

    def test_extra_or_renamed_file_is_rejected(self):
        from release import check_inventory
        extra = self.folder / "other.ipa"
        extra.touch()
        with self.assertRaises(ValueError):
            check_inventory(self.plan, self.folder)
        extra.unlink()
        (self.folder / self.plan.source).rename(self.folder / "wrong-source.zip")
        with self.assertRaises(ValueError):
            check_inventory(self.plan, self.folder)

    def test_rehearsal_cannot_be_relabelled_as_a_tag_build(self):
        from dataclasses import replace
        from release import check_inventory
        with self.assertRaisesRegex(ValueError, "元数据"):
            check_inventory(replace(self.plan, rehearsal=False), self.folder)
