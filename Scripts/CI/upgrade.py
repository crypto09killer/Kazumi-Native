"""Exercise fresh install and an in-place upgrade with two iOS simulator builds."""
import argparse
import json
import math
from pathlib import Path
import plistlib
import subprocess
import tempfile
from uuid import uuid4

from release_policy import digest, read_version, validate_previous
from results import read_results, validate, validate_selection
from simulator import simctl

BUNDLE = "app.kazuminative.viewer"
CASE = "KazumiUITests/testVersionTransition"
ROOT = Path(__file__).resolve().parents[2]


def validate_app(app, version, build):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if (info.get("CFBundleIdentifier") != BUNDLE or info.get("DTPlatformName") != "iphonesimulator"
            or info.get("CFBundleShortVersionString") != version or info.get("CFBundleVersion") != build
            or not (app / "Kazumi.debug.dylib").is_file()):
        raise ValueError(f"需要 {version} 构建 {build} 的 Debug 模拟器应用")
    print(f"已检查 {version} 构建 {build}", flush=True)


def run_case(device, original, app, phase, identifier, results):
    plan = plistlib.loads(original.read_bytes())
    target = plan["KazumiUITests"]
    if not target.get("IsUITestBundle") or plan["__xctestrun_metadata__"]["FormatVersion"] != 1:
        raise ValueError("需要 Kazumi 方案的 build-for-testing 计划")
    target["UITargetAppPath"] = str(app)
    target["DependentProductPaths"] = [str(app)] + [
        item for item in target["DependentProductPaths"] if "KazumiUITests-Runner.app" in item
    ]
    target["OnlyTestIdentifiers"] = [CASE]
    target["EnvironmentVariables"].update(KAZUMI_UPGRADE_PHASE=phase, KAZUMI_UPGRADE_ID=identifier)
    result = results / f"{phase}.xcresult"
    print(f"开始 {phase}", flush=True)
    with tempfile.NamedTemporaryFile(dir=original.parent, suffix=".xctestrun") as file:
        plistlib.dump({"KazumiUITests": target, "__xctestrun_metadata__": plan["__xctestrun_metadata__"]}, file)
        file.flush()
        subprocess.run([
            "xcodebuild", "test-without-building", "-xctestrun", file.name,
            "-destination", f"platform=iOS Simulator,id={device}", "-parallel-testing-enabled", "NO",
            "-resultBundlePath", result,
        ], check=True, timeout=420)
    validate(read_results(result, "summary"))
    validate_selection(read_results(result, "tests"), ["KazumiUITests/" + CASE])


def library(device, identifier):
    data = Path(simctl("get_app_container", device, BUNDLE, "data"))
    root = data / "Library/Application Support" / f"Test-{identifier}"
    file = root / "library-v1.json"
    entries = json.loads(file.read_bytes())["entries"] if file.exists() else {}
    return root, entries


def saved(device, identifier):
    root, entries = library(device, identifier)
    if len(entries) != 1:
        raise ValueError("旧版媒体库应只有一部测试作品")
    entry = next(iter(entries.values()))
    shelf = entry.get("shelf")
    files = entry.get("files")
    count = len(files) if isinstance(files, dict) else "未知"
    progress = entry.get("progress")
    first = progress.get("1") if isinstance(progress, dict) else None
    elapsed = first.get("elapsed") if isinstance(first, dict) else None
    valid = type(elapsed) in (int, float) and math.isfinite(elapsed)
    state = shelf if type(shelf) is int else "未知"
    position = f"{elapsed} 秒" if valid else "未知"
    print(f"测试库追番状态 {state}，视频记录 {count}，第 1 集进度 {position}", flush=True)
    if state != 3:
        raise ValueError("追番状态应为在看（3）")
    if count != 2:
        raise ValueError(f"媒体库应有 2 条视频记录，实际为 {count}")
    if not valid:
        raise ValueError("第 1 集进度缺失或无效")
    if elapsed < 12:
        raise ValueError(f"第 1 集进度应至少为 12 秒，实际为 {elapsed} 秒")
    movies = {f.relative_to(root): digest(f) for f in (root / "Media").rglob("*.mp4")}
    if len(movies) != 2:
        raise ValueError("未保留两个媒体库视频副本")
    return entries, movies


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("family", choices=("phone", "pad"))
    parser.add_argument("previous", type=Path, help="升级前的 Debug 模拟器 Kazumi.app")
    parser.add_argument("plan", type=Path, help="当前 build-for-testing 的 Kazumi_iphonesimulator*.xctestrun")
    parser.add_argument("--previous-version", required=True, help="旧版营销版本号")
    parser.add_argument("--previous-build", required=True, help="旧版构建号")
    args = parser.parse_args()
    plan = args.plan.resolve(strict=True)
    previous = args.previous.resolve(strict=True)
    current = plan.parent / "Debug-iphonesimulator/Kazumi.app"
    new_version = read_version(ROOT / "Config/Versions.xcconfig")
    validate_previous(args.previous_version, args.previous_build, *new_version)
    validate_app(previous, args.previous_version, args.previous_build)
    validate_app(current, *new_version)
    results = ROOT / ".builds/upgrade" / str(uuid4())
    results.mkdir(parents=True)
    device = subprocess.check_output(
        ["python3", ROOT / "Scripts/CI/simulator.py", args.family, "--temporary"], text=True
    ).strip()
    try:
        simctl("bootstatus", device, "-b")
        fresh, identifier = str(uuid4()).upper(), str(uuid4()).upper()
        simctl("install", device, current)
        run_case(device, plan, current, "fresh", fresh, results)
        if library(device, fresh)[1]:
            raise ValueError("新装应用应无历史数据")
        simctl("uninstall", device, BUNDLE)
        simctl("install", device, previous)
        run_case(device, plan, previous, "seed", identifier, results)
        before = saved(device, identifier)
        simctl("install", device, current)
        if before != saved(device, identifier):
            raise ValueError("覆盖安装改变了媒体库内容或视频文件")
        run_case(device, plan, current, "upgrade", identifier, results)
        entries, files = saved(device, identifier)
        if entries.keys() != before[0].keys() or files != before[1]:
            raise ValueError("升级后作品标识或媒体文件内容发生变化")
        print("全新安装与覆盖升级通过。媒体库、两个视频、追番、历史续播和播放偏好均已验证。")
    finally:
        subprocess.run(["xcrun", "simctl", "shutdown", device], check=False)
        simctl("delete", device)


if __name__ == "__main__":
    main()
