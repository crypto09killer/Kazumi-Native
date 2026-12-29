"""本机标准验收与 main 发版前排队复核。只读 GitHub，不发布、不合并。"""
import argparse
import json
import subprocess
import sys
import time

from capacity_local import candidate, collect, require, verify
from capacity_policy import assess


REPO = "styxyyc/Kazumi-Native"


def api(path):
    raw = subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}"], text=True, timeout=90)
    return json.loads(raw)


def review(run_id):
    identity = candidate()
    head = identity["head"]
    require(head == identity["base"], "请检出已同步的 origin/main 发布候选")
    checks = verify(identity)
    path = f"actions/runs/{run_id}"
    run = api(path)
    require(run["path"] == ".github/workflows/apple.yml" and run["event"] == "push"
            and run["head_branch"] == "main" and run["head_sha"] == head
            and run["head_repository"]["full_name"] == REPO, "需要同一提交的 main 推送工作流")
    result = api(f"{path}/jobs?filter=all&per_page=100")
    require(result["total_count"] == len(result["jobs"]), "作业记录不完整，请人工复核")
    seconds, missing = assess(run, result["jobs"],
                              lambda i: api(f"check-runs/{i}/annotations?per_page=100"), time.time())
    require(api("git/ref/heads/main")["object"]["sha"] == head and candidate() == identity,
            "主线或本机候选已变更")
    url = f"https://github.com/{REPO}/actions/runs/{run_id}"
    print(f"发版候选 {head}，文件树 {identity['tree']}，{url}")
    print(f"托管机最长未分配 {seconds} 秒。按本机结果验收，以下托管项未执行。")
    for job in missing:
        print(f'- {job["name"]} {url}/job/{job["id"]}')
    for key, check in checks.items():
        print("-", key, *check["summary"])
    print("本机 Mac 仅无窗口检查。另核对发布产物、升级回退及签名。未打标签，未发布。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("local", help="运行本机标准验收并保留日志")
    commands.add_parser("release", help="复核 main 队列与本机记录").add_argument("run_id", type=int)
    args = parser.parse_args()
    try:
        if args.command == "local":
            collect()
        else:
            review(args.run_id)
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"无法确认本机验收或排队条件。{error}")


if __name__ == "__main__":
    main()
