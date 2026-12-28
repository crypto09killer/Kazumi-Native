import unittest
from simulator import choose_device


def dev(name, udid, available=True):
    return {"name": name, "udid": udid, "isAvailable": available}


class TestChooseDevice(unittest.TestCase):
    def test_excludes_old_ios_and_unavailable(self):
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-9-3": [dev("iPhone 17 Pro Max", "u-9")],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-4": [dev("iPhone 17 Pro Max", "u-26")],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [
                dev("iPhone 17 Pro Max", "u-off", False),
                dev("iPhone 16", "u-on"),
            ],
        }
        self.assertEqual(choose_device(devices, "phone")["udid"], "u-on")

    def test_sorts_versions_numerically(self):
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-27-9": [dev("iPhone 17 Pro Max", "u-27-9")],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-10": [dev("iPhone 17", "u-27-10")],
        }
        self.assertEqual(choose_device(devices, "phone")["udid"], "u-27-10")

    def test_prefers_target_models_with_family_fallback(self):
        rt = "com.apple.CoreSimulator.SimRuntime.iOS-27-3"
        pool = [
            dev("iPhone 17", "u-p"), dev("iPhone 17 Pro Max", "u-max"),
            dev("iPad Pro", "u-pro"), dev("iPad Air 11-inch (M4)", "u-air"),
        ]
        self.assertEqual(choose_device({rt: pool}, "phone")["udid"], "u-max")
        self.assertEqual(choose_device({rt: pool}, "pad")["udid"], "u-air")
        self.assertEqual(choose_device({rt: [dev("iPad mini", "u-mini")]}, "pad")["udid"], "u-mini")

    def test_raises_value_error_when_missing(self):
        devices = {"com.apple.CoreSimulator.SimRuntime.iOS-26-5": [dev("iPhone 17 Pro Max", "u-old")]}
        with self.assertRaises(ValueError):
            choose_device(devices, "phone")
        with self.assertRaises(ValueError):
            choose_device({
                "com.apple.CoreSimulator.SimRuntime.iOS-27-3": [dev("iPad Pro", "pad")],
                "com.apple.CoreSimulator.SimRuntime.tvOS-27-3": [dev("iPhone 17", "tv")],
            }, "phone")
