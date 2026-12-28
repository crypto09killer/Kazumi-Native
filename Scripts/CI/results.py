"""Fail closed if Xcode reports success but selected tests are absent or skipped."""
import json
import subprocess
import sys


def validate(summary):
    total = summary["totalTestCount"]
    passed = summary["passedTests"]
    skipped = summary["skippedTests"]
    print(f"执行结果：{passed}/{total} 通过，{skipped} 跳过。")
    if summary["result"] != "Passed" or total != passed or skipped or not total:
        raise ValueError("关键集成用例存在失败、未运行或跳过项")
    return passed


if __name__ == "__main__":
    data = subprocess.check_output([
        "xcrun", "xcresulttool", "get", "test-results", "summary", "--path", sys.argv[1]
    ])
    validate(json.loads(data))
