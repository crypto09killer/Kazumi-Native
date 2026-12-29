"""Release fallback is for a 15-minute lack of hosted Mac capacity only."""
from datetime import datetime

from capacity_local import require


DOCS = "Documentation and validation"
GATE = "Apple CI Gate"
CORE = "Swift offline"
APPS = {"Apple / phone", "Apple / pad", "Apple / mac"}
UNASSIGNED = "The job was not acquired by Runner of type hosted even after multiple attempts"
WAIT_SECONDS = 15 * 60


def instant(value):
    stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    require(stamp.tzinfo is not None, "缺少时区")
    return stamp.timestamp()


def unassigned(job, notes, now):
    label = "macos-26" if job["name"] == CORE else "xcode-27"
    require(job["labels"] == [label] and job["runner_id"] in (None, 0)
            and not job["runner_name"] and job["steps"] == [],
            f'{job["name"]} 已分配机器、有执行记录或标签不符')
    if job["status"] == "queued" and job["conclusion"] is None:
        end = now
    else:
        require(job["status"] == "completed" and job["conclusion"] == "cancelled",
                f'{job["name"]} 并非未分配')
        failures = [n["message"].strip() for n in notes(job["id"]) if n["annotation_level"] == "failure"]
        require(failures == [UNASSIGNED], "取消原因不是托管机未分配")
        end = instant(job["completed_at"])
    return int(end - instant(job["created_at"]))


def assess(run, jobs, notes, now):
    """Return the longest wait and unresolved checks. Never add parallel queues."""
    current = {}
    for job in jobs:
        require(job["run_id"] == run["id"] and job["head_sha"] == run["head_sha"],
                "作业与候选不匹配")
        if job["run_attempt"] == run["run_attempt"]:
            require(job["name"] not in current, "本轮作业重名")
            current[job["name"]] = job
        if job["name"] == GATE and job["conclusion"] == "failure":
            failures = [s["name"] for s in job["steps"] if s["conclusion"] == "failure"]
            require(failures == ["Require all applicable checks"], "汇总作业自身失败")
        elif job["conclusion"] == "cancelled" and job["name"] in APPS | {CORE}:
            # A cancelled test or manual cancellation cannot become a capacity exception.
            if job["run_attempt"] != run["run_attempt"]:
                unassigned(job, notes, now)
        else:
            require(job["conclusion"] in (None, "success", "skipped"),
                    f'{job["name"]} 有实际失败或异常结束')
    require(current[DOCS]["conclusion"] == "success", "Linux 快检未通过")
    if current[CORE]["conclusion"] != "success":
        require(all(current[n]["conclusion"] == "skipped" for n in APPS & current.keys()),
                "Swift 与平台任务状态不一致")
        waiting = [current[CORE]]
    else:
        require(APPS <= current.keys(), "没有完整的三端作业记录")
        waiting = [current[n] for n in sorted(APPS) if current[n]["conclusion"] != "success"]
    require(waiting, "没有待补的托管检查，请按正常路径验收")
    seconds = max(unassigned(j, notes, now) for j in waiting)
    require(seconds >= WAIT_SECONDS, f"最长未分配时间 {seconds} 秒，未满 15 分钟")
    return seconds, waiting
