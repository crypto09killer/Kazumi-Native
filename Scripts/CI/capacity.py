"""Read-only GitHub checks for a manual, PR-only Apple runner exception."""
import argparse
import json
import subprocess
import sys

from capacity_local import candidate, collect, git, require, verify
from capacity_policy import GATE, MATRIX, assess, instant


REPO = "styxyyc/Kazumi-Native"
WEB = f"https://github.com/{REPO}"
QUERY = """
query($n:Int!) {
  repository(owner:"styxyyc",name:"Kazumi-Native") {
    viewerPermission
    pullRequest(number:$n) {
      createdAt headRefOid headRefName baseRefOid baseRefName state isDraft isCrossRepository
      mergeStateStatus mergeable reviewDecision
      potentialMergeCommit { tree { oid } parents(first:2) { nodes { oid } } }
      reviewThreads(first:100) { totalCount nodes { isResolved } }
      commits(last:1) { nodes { commit { statusCheckRollup { contexts(first:100) {
        totalCount nodes { ... on CheckRun { name conclusion status detailsUrl isRequired(pullRequestNumber:$n) } }
      } } } } }
    }
  }
}
"""


def gh(*args):
    return subprocess.check_output(["gh", *args], text=True, timeout=90)


def api(path):
    return json.loads(gh("api", f"repos/{REPO}/{path}"))


def jobs_for(run_id):
    path = f"repos/{REPO}/actions/runs/{run_id}/jobs?filter=all&per_page=100"
    pages = json.loads(gh("api", "--paginate", "--slurp", path))
    jobs = [job for page in pages for job in page["jobs"]]
    require(pages and all(p["total_count"] == len(jobs) for p in pages), "未读全作业")
    return jobs


def notes(job_id):
    return api(f"check-runs/{job_id}/annotations?per_page=100")


def gate_log(job):
    return gh("run", "view", str(job["run_id"]), "--repo", REPO, "--attempt", str(job["run_attempt"]),
              "--job", str(job["id"]), "--log")


def pull(number):
    reply = json.loads(gh("api", "graphql", "-f", "query=" + QUERY, "-F", f"n={number}"))
    require(not reply.get("errors"), "无法核准 PR 状态")
    repo = reply["data"]["repository"]
    require(repo["viewerPermission"] == "ADMIN", "需要仓库管理员")
    return repo["pullRequest"]


def validate_pr(pr, identity, run, jobs):
    require(pr["state"] == "OPEN" and not pr["isDraft"] and not pr["isCrossRepository"]
            and pr["baseRefName"] == "main" and pr["baseRefOid"] == identity["base"]
            and pr["mergeable"] == "MERGEABLE"
            and pr["mergeStateStatus"] == "BLOCKED", "不是可审查的本仓库 main PR")
    require(pr["headRefOid"] == run["head_sha"] == identity["head"]
            and pr["headRefName"] == run["head_branch"] and run["head_repository"]["full_name"] == REPO
            and instant(run["created_at"]) >= instant(pr["createdAt"])
            and run["event"] == "pull_request" and run["path"] == ".github/workflows/apple.yml",
            "工作流、来源或提交不一致")
    merge = pr["potentialMergeCommit"]
    require(merge and [n["oid"] for n in merge["parents"]["nodes"]] == [pr["baseRefOid"], identity["head"]]
            and merge["tree"]["oid"] == identity["tree"], "候选合并树或基线已变更")
    threads = pr["reviewThreads"]
    require(pr["reviewDecision"] in (None, "APPROVED") and len(threads["nodes"]) == threads["totalCount"]
            and all(t["isResolved"] for t in threads["nodes"]), "仍有未决评审")
    contexts = pr["commits"]["nodes"][0]["commit"]["statusCheckRollup"]["contexts"]
    latest = {j["name"]: j for j in jobs if j["run_attempt"] == run["run_attempt"]}
    require(contexts["totalCount"] == len(contexts["nodes"]) == len(latest)
            and {c["name"] for c in contexts["nodes"]} == set(latest), "检查数量或来源有变化")
    for c in contexts["nodes"]:
        job = latest[c["name"]]
        require(c["status"] == "COMPLETED" and c["conclusion"] == job["conclusion"].upper()
                and c["isRequired"] == (c["name"] == GATE), "必需检查或结果不一致")
        if c["isRequired"]:
            require(c["detailsUrl"] == f'{WEB}/actions/runs/{run["id"]}/job/{job["id"]}', "门禁不是本轮作业")


def validate_rules():
    rule = api("rulesets/30714024")
    expected = [{"context": GATE, "integration_id": 15368}]
    require(rule["enforcement"] == "active" and rule["current_user_can_bypass"] == "pull_requests_only"
            and rule["conditions"]["ref_name"] == {"include": ["refs/heads/main"], "exclude": []}
            and len(rule["rules"]) == 1 and rule["rules"][0]["type"] == "required_status_checks"
            and rule["rules"][0]["parameters"]["required_status_checks"] == expected
            and rule["bypass_actors"] == [{"actor_id": 5, "actor_type": "RepositoryRole",
                                           "bypass_mode": "pull_request"}], "管理员的 PR 内例外权限或规则集已变更")
    active = api("rules/branches/main")
    require(len(active) == 1 and active[0]["ruleset_id"] == rule["id"] == 30714024
            and active[0]["type"] == "required_status_checks"
            and active[0]["parameters"] == rule["rules"][0]["parameters"], "main 的实际保护规则不符")


def review(number):
    identity = candidate()
    checks = verify(identity)
    pr = pull(number)
    validate_rules()
    runs = api(f'actions/workflows/apple.yml/runs?event=pull_request&head_sha={identity["head"]}&per_page=2')
    require(runs["total_count"] == len(runs["workflow_runs"]) == 1, "该提交缺少唯一的 PR 工作流")
    run = runs["workflow_runs"][0]
    jobs = jobs_for(run["id"])
    validate_pr(pr, identity, run, jobs)
    require(not git("diff", "--name-only", pr["baseRefOid"], "HEAD", "--", ".github/workflows"),
            "工作流本身有变更，请按正常检查合入")
    seconds, missed = assess(run, jobs, notes, gate_log)
    # Re-read mutable refs, reviews, checks and results after fetching historical logs.
    validate_rules()
    require(pr == pull(number) and candidate() == identity and checks == verify(identity), "复核期间状态有变化")
    latest = api(f'actions/runs/{run["id"]}')
    require(all(latest[k] == run[k] for k in ("run_attempt", "status", "head_sha", "conclusion")),
            "工作流已更新")
    url = f'{WEB}/actions/runs/{run["id"]}'
    print(f'PR #{number} 可进入管理员人工复核。未合入。')
    print(f'基线 {pr["baseRefOid"]}，提交 {identity["head"]}，文件树 {identity["tree"]}')
    print(f'{url} 共 {run["run_attempt"]} 轮，托管机未分配，去重等待 {seconds} 秒。')
    for job in jobs:
        if job["id"] in missed:
            print(f'- 第 {job["run_attempt"]} 轮 {job["name"]} 未执行，{url}/job/{job["id"]}')
    if any(j["run_attempt"] == run["run_attempt"] and j["name"] == MATRIX for j in jobs):
        print("- 核心未获运行器。三端任务均未执行。")
    for key, check in checks.items():
        print("-", key, *check["summary"])
    print("Apple CI Gate 仍未通过。本机未运行 Mac 图形宿主。核对额外验收与缺项，记录后人工决定。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("local", help="运行本机验收并保留日志")
    commands.add_parser("review", help="只读复核").add_argument("pr", type=int)
    args = parser.parse_args()
    try:
        if args.command == "local":
            collect()
        else:
            review(args.pr)
    except (ValueError, KeyError, TypeError, IndexError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"无法确认容量例外，请勿绕过。{error}")


if __name__ == "__main__":
    main()
