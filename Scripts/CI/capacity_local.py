"""Collect local evidence for a manual review. No GitHub credentials required."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def require(ok, message):
    if not ok:
        raise ValueError(message)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def candidate():
    require(not os.environ.get("GITHUB_ACTIONS"), "仅供维护者在本机运行")
    require(Path.cwd().resolve() == Path(git("rev-parse", "--show-toplevel")).resolve(), "在工程根目录运行")
    require(not git("status", "--porcelain"), "需要干净的本地检出")
    base = git("rev-parse", "refs/remotes/origin/main")
    require(git("merge-base", "HEAD", base) == base, "请先同步 main，重新核验合并后的候选")
    return {"head": git("rev-parse", "HEAD"), "tree": git("rev-parse", "HEAD^{tree}"), "base": base}


CHECKS = {
    "docs": [sys.executable, "Scripts/CheckDocumentation.py"],
    "python": [sys.executable, "-m", "unittest", "discover", "-s", "Scripts/CI", "-p", "test_*.py"],
    **{key: ["bash", "Scripts/CI/check.sh", key] for key in ("core", "mac", "phone", "pad")},
}
# Require affirmative results in addition to the exit code. Record only whitelisted summaries.
MARKERS = {
    "docs": [r"[1-9]\d* Markdown files, \d+ links, \d+ scenes, \d+ images"],
    "python": [r"Ran [1-9]\d* tests? in [0-9.]+s", r"OK$"],
    "core": [r"Swift 离线测试通过 [1-9]\d* 项，跳过 \d+ 项。", r"已核对核心导出符号。"],
    "mac": [r"Mac 应用架构检查通过，仅包含 arm64。", r"本机回环流已停止。", r"本地仅运行无窗口验证。"],
    "phone": [r"iPhone .+ \(iOS Simulator [\d.]+\) 执行 [1-9]\d* 项，全部通过，0 跳过。"],
    "pad": [r"iPad .+ \(iOS Simulator [\d.]+\) 执行 [1-9]\d* 项，全部通过，0 跳过。"],
}


def inspect(folder):
    results = {}
    for key, markers in MARKERS.items():
        data = (folder / (key + ".log")).read_bytes()
        text = data.decode(errors="replace")
        summary = []
        for marker in markers:
            match = re.search("^" + marker, text, re.MULTILINE)
            require(match, f"{key} 缺少成功记录")
            summary.append(match[0])
        results[key] = {"sha256": hashlib.sha256(data).hexdigest(), "summary": summary}
    return results


def collect():
    identity = candidate()
    parent = Path(".builds/ci-evidence")
    parent.mkdir(parents=True, exist_ok=True)
    require(git("check-ignore", str(parent / "local.json")), "本机记录必须由 Git 忽略")
    current = parent / "local.json"
    current.unlink(missing_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="local-", dir=parent))
    env = {k: v for k, v in os.environ.items()
           if k not in ("GH_TOKEN", "GITHUB_TOKEN", "KAZUMI_MAC_XCTEST", "RUNNER_ENVIRONMENT")}
    print("本机验收", identity["head"], folder, flush=True)
    for key, command in CHECKS.items():
        print(key, flush=True)
        with (folder / (key + ".log")).open("xb") as log:
            subprocess.run(command, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
        require(candidate() == identity, "本机检出已变化，请重新验证")
    proof = dict(identity, checks=inspect(folder), folder=folder.name)
    current.write_text(json.dumps(proof, ensure_ascii=False, indent=2) + "\n")
    print("已记录", current, "Mac 仅无窗口检查，未运行图形宿主。")


def verify(identity, current=Path(".builds/ci-evidence/local.json")):
    proof = json.loads(current.read_text())
    require(all(proof[k] == v for k, v in identity.items()), "本机验收提交或文件树已过期")
    name = proof["folder"]
    require(re.fullmatch(r"local-[a-zA-Z0-9_-]+", name), "本机记录目录无效")
    folder = current.parent / name
    require(not folder.is_symlink() and proof["checks"] == inspect(folder), "本机验收日志已变化")
    return proof["checks"]
