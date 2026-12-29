"""Decide whether the only missing Apple CI work is unassigned hosted capacity."""
from datetime import datetime
from itertools import groupby

from capacity_local import require


DOCS = "Documentation and validation"
GATE = "Apple CI Gate"
CORE = "Swift offline"
APPS = {"Apple / phone", "Apple / pad", "Apple / mac"}
MATRIX = "Apple / $" + "{{ matrix.target }}"
OPTIONAL = {"Optional public services", "Verify release artifacts"}
UNASSIGNED = "The job was not acquired by Runner of type hosted even after multiple attempts"
NOTICE = "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times."
WAIT_SECONDS = 30 * 60
ATTEMPTS = 2


def instant(value):
    require(isinstance(value, str), "排队时间缺失")
    stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(stamp.tzinfo is not None, "缺少时区")
    return stamp.timestamp()


def capacity_window(job, annotations):
    label = "macos-26" if job["name"] == CORE else "xcode-27"
    require(job["conclusion"] == "cancelled" and job["labels"] == [label]
            and job["runner_id"] in (None, 0) and not job["runner_name"] and job["steps"] == [],
            f'{job["name"]} 有执行记录、真实失败或运行器不符')
    notes = annotations(job["id"])
    messages = sorted((n["annotation_level"], n["message"].strip()) for n in notes)
    reason = [("failure", UNASSIGNED)]
    require(messages in (reason, reason + [("notice", NOTICE)]), "未确认官方未分配注释")
    # A rerun may copy a previous job under a fresh ID. Do not count its old interval again.
    start = max(instant(job["created_at"]), instant(job["started_at"]))
    end = instant(job["completed_at"])
    require(end > start, "缺少本轮独立排队时间")
    return start, end, job["id"]


def wait_seconds(windows):
    total = 0
    previous = 0
    for start, end, _ in sorted(windows):
        total += max(0, end - max(previous, start))
        previous = max(end, previous)
    return int(total)


def attempt(jobs, annotations, gate_log):
    cases = {j["name"]: j for j in jobs}
    require(len(cases) == len(jobs), "作业重名")
    blocked_core = cases[CORE]["conclusion"] == "cancelled"
    expected = {DOCS, GATE, CORE} | OPTIONAL | ({MATRIX} if blocked_core else APPS)
    require(set(cases) == expected, "作业缺失或出现未知作业")
    skipped = OPTIONAL | ({MATRIX} if blocked_core else set())
    require(all(cases[name]["conclusion"] == "skipped" for name in skipped), "跳过范围异常")
    windows = []
    for name in expected - skipped - {GATE}:
        job = cases[name]
        if job["conclusion"] == "success":
            require(job["runner_id"] and job["runner_name"] and job["steps"]
                    and all(step["conclusion"] in ("success", "skipped") for step in job["steps"])
                    and any(step["conclusion"] == "success" for step in job["steps"]), "缺少实际执行结果")
        else:
            require(name == CORE or name in APPS, "文档或脚本检查未通过")
            windows.append(capacity_window(job, annotations))

    gate = cases[GATE]
    failed = [(s["name"], s["conclusion"]) for s in gate["steps"] if s["conclusion"] != "success"]
    require(windows and gate["conclusion"] == "failure"
            and failed == [("Require all applicable checks", "failure")],
            "门禁未因容量受阻或已有正常合入路径")
    log = gate_log(gate)
    expected = ("Swift=abandoned, platforms=skipped" if blocked_core
                else "Swift=success, platforms=abandoned")
    summaries = [s.split("Z Documentation=", 1)[1] for s in log.splitlines() if "Z Documentation=" in s]
    require(summaries == [f"success, {expected} (required=true)"]
            and "##[error]Missing or unsuccessful required Apple checks" in log, "门禁日志不支持容量归因")
    return windows


def assess(run, jobs, annotations, gate_log):
    require(run["status"] == "completed" and run["conclusion"] == "failure", "等检查结束或正常合入")
    require(run["run_attempt"] >= ATTEMPTS, "至少需要两轮，先重试未分配的作业")
    require(len({j["id"] for j in jobs}) == len(jobs), "重复作业编号")
    require(all(j["run_id"] == run["id"] and j["head_sha"] == run["head_sha"]
                and j["status"] == "completed" for j in jobs), "作业属于其他提交或尚未结束")
    require({j["run_attempt"] for j in jobs} == set(range(1, run["run_attempt"] + 1)), "尝试记录不全")
    for j in jobs:
        require(j["name"] == GATE or j["conclusion"] in ("success", "skipped", "cancelled"),
                f'第 {j["run_attempt"]} 轮 {j["name"]} 有实际失败、超时或未知结果')
    windows = []
    groups = sorted(jobs, key=lambda j: j["run_attempt"])
    for _, group in groupby(groups, key=lambda j: j["run_attempt"]):
        current = attempt(list(group), annotations, gate_log)
        require(not windows or min(w[0] for w in current) >= max(w[1] for w in windows),
                "不同尝试复用了排队区间")
        windows.extend(current)
    seconds = wait_seconds(windows)
    require(seconds >= WAIT_SECONDS, f"去重等待 {seconds} 秒，未满 30 分钟")
    return seconds, [item[2] for item in sorted(windows)]
