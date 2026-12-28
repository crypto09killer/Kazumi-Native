import unittest

from project import require_common_core


def fixture():
    return {
        "rootObject": "root",
        "objects": {
            "root": {"isa": "PBXProject", "packageReferences": ["local", "other"]},
            "local": {"isa": "XCLocalSwiftPackageReference", "relativePath": "Core"},
            "other": {"isa": "XCLocalSwiftPackageReference", "relativePath": "Other"},
            "phone": {"isa": "PBXNativeTarget", "name": "Kazumi", "buildPhases": ["f1"],
                      "packageProductDependencies": ["p1"]},
            "mac": {"isa": "PBXNativeTarget", "name": "KazumiMac", "buildPhases": ["f2"],
                    "packageProductDependencies": ["p2"]},
            "p1": {"isa": "XCSwiftPackageProductDependency", "productName": "KazumiCore", "package": "local"},
            "p2": {"isa": "XCSwiftPackageProductDependency", "productName": "KazumiCore", "package": "local"},
            "f1": {"isa": "PBXFrameworksBuildPhase", "files": ["b1"]},
            "f2": {"isa": "PBXFrameworksBuildPhase", "files": ["b2"]},
            "b1": {"isa": "PBXBuildFile", "productRef": "p1"},
            "b2": {"isa": "PBXBuildFile", "productRef": "p2"},
        },
    }


class ProjectTests(unittest.TestCase):
    def test_requires_shared_reference_and_actual_linkage(self):
        require_common_core(fixture())
        for obj, key, value in (("p2", "package", "other"), ("p1", "productName", "Copy"),
                                ("f2", "files", []), ("other", "relativePath", "Core")):
            project = fixture()
            project["objects"][obj][key] = value
            with self.subTest(obj=obj, key=key), self.assertRaises(ValueError):
                require_common_core(project)
