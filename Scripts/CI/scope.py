"""Run both clients unless the entire PR changes documentation only."""
import json
import os
from pathlib import Path
import subprocess


def needs_apps(paths):
    def documentation(path):
        return (path.startswith("Documentation/") and path.endswith((".md", ".png", ".jpg", ".webp", ".gif"))) or (
            "/" not in path and path.endswith(".md") and path not in {"NOTICE.md", "THIRD_PARTY_LICENSES.md"}
        )

    return not paths or any(not documentation(path) for path in paths)


if __name__ == "__main__":
    base = os.environ.get("BASE_SHA")
    paths = []
    if base:
        # The PR checkout is the test merge. Include both names of a move out of the source tree.
        diff = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD", "--"])
        paths = [os.fsdecode(p) for p in diff.split(b"\0") if p]
    apps = needs_apps(paths)
    targets = ["phone", "pad", "mac"]
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        print(f"apps={str(apps).lower()}", file=output)
        print(f"targets={json.dumps(targets)}", file=output)
    print("构建及集成测试", ", ".join(targets) if apps else "仅修改文档，跳过 Swift 和平台检查")
