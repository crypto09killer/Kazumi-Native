"""Swift Testing counts skips in its console total. Report separate counts in CI."""
from pathlib import Path
import os
import sys
import xml.etree.ElementTree as ET


def summarize(root):
    cases = root.findall(".//testcase")
    skipped = [case.get("name") for case in cases if case.find("skipped") is not None]
    if root.findall(".//failure") or root.findall(".//error") or len(cases) == len(skipped):
        raise ValueError("没有成功执行核心测试，或测试中存在失败")
    unexpected = set(skipped) - {
        "publicCatalog()", "publicRuleCatalog()", "onlineCatalogPagesHaveRealContinuations()",
        "upstreamCorpus()", "activeRuleSamples()", "publicMacDirectories()",
    }
    if unexpected:
        raise ValueError(f"有预期外的跳过项：{sorted(unexpected)}")
    return f"Swift 离线测试通过 {len(cases) - len(skipped)} 项，跳过 {len(skipped)} 项。{'、'.join(sorted(skipped))}"


if __name__ == "__main__":
    message = summarize(ET.parse(sys.argv[1]))
    print(message)
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as file:
            print(message, file=file)
