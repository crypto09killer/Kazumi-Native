"""Run the named selectors and verify that Xcode actually executed each one."""
import json
import os
import plistlib
from pathlib import Path
import subprocess
import sys
from uuid import uuid4

SHARED = (
    "SharedCoreTests/testCommonRecoveryWindowsAndCutBoundaries",
    "SharedCoreTests/testPlatformIdentityAndOfflineComments",
    "AutomaticPlaybackTests/testOnlyTheCurrentEpisodeCanInheritWorkAndStoppingCancelsIt",
)
MOBILE = tuple(f"KazumiTests/{name}" for name in SHARED) + (
    "KazumiTests/CatalogPagerTests",
    "KazumiTests/RemotePlaybackTests/testPrefetchJoinsDisplayAndCannotPublishAnUnseenCover",
    "KazumiTests/RemotePlaybackTests/testCancelledPosterCannotOverwriteNewRequestAfterClearing",
    "KazumiTests/HomeIconTests/testCompiledIconDeclarationsAndPreviews",
    "KazumiTests/HomeIconTests/testLaunchAssetsContainOnlyTheFoldAndTheLightFadesBeforeThePage",
    "KazumiTests/StorageTests",
    "KazumiTests/ProgressiveStatisticsTests",
    "KazumiTests/RuleStoreTests/testStandbyRespectsNetworkAndPowerAndPersistsIndependently",
    "KazumiTests/MediaSelectionTests/testStaleStandbyRetriesItsExactRoadOnceAheadOfUnprovenSites",
    "KazumiTests/MediaSelectionTests/testClosingDuringPreviewDiscardsLateResults",
    "KazumiUITests/PlaybackTimeTests/testElapsedTimeIncludesMinutesAndHours",
    "KazumiUITests/KazumiUITests/testLocalLibrarySearch",
    "KazumiUITests/KazumiUITests/testSearchAndRestartAnEpisode",
    "KazumiUITests/KazumiUITests/testShortcutColdLaunchAndResume",
)
MAC = tuple(f"KazumiMacTests/{name}" for name in SHARED) + (
    "KazumiMacTests/MacTests/testContinuousNumbersKeepSeasonIndexForSources",
    "KazumiMacTests/MacTests/testBundledMovie",
    "KazumiMacTests/MacWorkflowTests/testFolderPlaybackQuitReopenAndRemoveCopies",
)


def validate(summary):
    total = summary["totalTestCount"]
    passed = summary["passedTests"]
    skipped = summary["skippedTests"]
    message = f"执行结果为 {passed}/{total} 通过，{skipped} 跳过。"
    if summary["result"] != "Passed" or total != passed or skipped or not total:
        raise ValueError(message + "关键集成用例存在失败、未运行或跳过项")
    print(message)
    return passed


def cases(nodes):
    for node in nodes:
        if node["nodeType"] == "Test Case" and node.get("result") == "Passed":
            # test://com.apple.xcode/<project>/<test target>/<suite>/<case>
            yield "/".join(node["nodeIdentifierURL"].rstrip("/").split("/")[-3:]).removesuffix("()")
        yield from cases(node.get("children", []))


def validate_selection(report, selectors):
    executed = set(cases(report["testNodes"]))
    missing = [name for name in selectors if not any(case == name or case.startswith(name + "/")
                                                     for case in executed)]
    if missing:
        raise ValueError(f"未执行指定用例：{', '.join(missing)}")
    return sorted(executed)


def read_results(path, report):
    return json.loads(subprocess.check_output(
        ["xcrun", "xcresulttool", "get", "test-results", report, "--path", path]
    ))


def mac_test_plan(work, environment):
    # A generic Actions flag alone must never start an app on a personal Mac.
    if (environment.get("GITHUB_ACTIONS") != "true" or environment.get("RUNNER_ENVIRONMENT") != "github-hosted"
            or environment.get("KAZUMI_MAC_XCTEST") != "1"):
        raise ValueError("Mac XCTest 宿主仅允许在显式启用的 GitHub 托管隔离作业运行")
    plans = list((work / "DerivedData/Build/Products").glob("KazumiMac_macosx*.xctestrun"))
    if len(plans) != 1:
        raise ValueError("需要 CheckMac.sh 生成的唯一 KazumiMac 测试计划")
    plan = plistlib.loads(plans[0].read_bytes())
    host = plan.get("KazumiMacTests", {})
    if (set(plan) != {"KazumiMacTests", "__xctestrun_metadata__"} or host.get("IsUITestBundle")
            or host.get("TestHostPath") != "__TESTROOT__/Debug/KazumiMac.app"
            or host.get("TestBundlePath") != "__TESTHOST__/Contents/PlugIns/KazumiMacTests.xctest"):
        raise ValueError("计划应仅包含 KazumiMacTests 宿主测试，不得包含前台自动化")
    return plans[0]


def test_command(family, destination, work, result):
    if family == "mac":
        invocation = ["-xctestrun", mac_test_plan(work, os.environ), "test-without-building"]
        selected = MAC
    elif family in ("phone", "pad"):
        invocation = ["-project", "Kazumi.xcodeproj", "-scheme", "Kazumi", "-configuration", "Debug",
                      "-derivedDataPath", work / "DerivedData", "-disableAutomaticPackageResolution",
                      "-jobs", "2", "test"]
        selected = MOBILE
    else:
        raise ValueError(f"未知测试平台 {family}")
    return ["xcodebuild", *invocation, "-destination", destination, "-parallel-testing-enabled", "NO",
            "-resultBundlePath", result, *(f"-only-testing:{name}" for name in selected)]


def run(family, destination, work):
    selected = MAC if family == "mac" else MOBILE
    work.mkdir(parents=True, exist_ok=True)
    result = work / f"{uuid4()}.xcresult"
    subprocess.run(test_command(family, destination, work, result), check=True)
    count = validate(read_results(result, "summary"))
    report = read_results(result, "tests")
    passed = validate_selection(report, selected)
    devices = ", ".join(
        f"{d.get('modelName', family)} ({d['platform']} {d['osVersion']})" for d in report["devices"]
    )
    message = f"{devices} 执行 {count} 项，全部通过，0 跳过。\n" + "\n".join(f"- {name}" for name in passed)
    print(message)
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as output:
            print(message, file=output)


if __name__ == "__main__":
    run(sys.argv[1], sys.argv[2], Path(sys.argv[3]))
