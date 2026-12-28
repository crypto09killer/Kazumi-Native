"""Select an available CI simulator, or provision a disposable one for local use."""
import json
import re
import subprocess
import sys
from uuid import uuid4


def version(identifier):
    match = re.fullmatch(r"com.apple.CoreSimulator.SimRuntime.iOS-(\d+(?:-\d+)*)", identifier)
    return tuple(map(int, match[1].split("-"))) if match else ()


def choose_device(devices, family):
    prefix, preferred = {"phone": ("iPhone", "iPhone 17 Pro Max"), "pad": ("iPad", "iPad Air 11-inch (M4)")}[family]
    options = []
    for runtime, devices_for_runtime in devices.items():
        os_version = version(runtime)
        if os_version < (27,):
            continue
        for item in devices_for_runtime:
            if item["isAvailable"] and item["name"].startswith(prefix):
                options.append((os_version, item["name"] == preferred, item))
    if not options:
        raise ValueError(f"未安装可用的 iOS 27+ {prefix} 模拟器，无法验证此平台")
    return max(options, key=lambda choice: choice[:2])[2]


def simctl(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True).strip()


if __name__ == "__main__":
    family = sys.argv[1]
    devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
    selected = choose_device(devices, family)
    runtime = next(key for key, candidates in devices.items() if selected in candidates)
    print(f"{selected['name']} on iOS {'.'.join(map(str, version(runtime)))}", file=sys.stderr)
    if "--temporary" in sys.argv:
        print(simctl("create", "Kazumi CI " + uuid4().hex[:8], selected["deviceTypeIdentifier"], runtime))
    else:
        print(selected["udid"])
