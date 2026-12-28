"""Confirm the test transport exists in Debug and is absent in Release."""
from pathlib import Path
import subprocess


def exports(configuration):
    products = Path(".builds/core") / configuration
    # Xcode's Swift Build links the target object. Native SwiftPM emits per-source objects.
    candidates = (products / "KazumiCore.o", products / "KazumiCore.build/DandanPlay.swift.o")
    obj = next((candidate for candidate in candidates if candidate.is_file()), None)
    if obj is None:
        raise FileNotFoundError(f"无法核验 {configuration} 的 KazumiCore 符号")
    symbols = subprocess.check_output(["xcrun", "nm", "-g", obj])
    return subprocess.check_output(["xcrun", "swift-demangle"], input=symbols).decode()


if __name__ == "__main__":
    for config in ("debug", "release"):
        symbols = exports(config)
        if "KazumiCore.DandanPlay.search(" not in symbols:
            raise SystemExit(f"{config} 缺少公开搜索接口，无法验证发布边界")
        if ("KazumiCore.DandanPlay.fixture(" in symbols) != (config == "debug"):
            raise SystemExit(f"{config} 中的弹幕测试入口与配置不符")
    print("已核对核心导出符号。Debug 包含离线弹幕入口，Release 移除该入口并保留正常搜索。")
