"""Collect an opt-in trace of an existing Kazumi process, or prepare local acceptance sheets."""
import argparse
from collections import Counter
import csv
from datetime import datetime, timezone
import math
import os
from pathlib import Path
import shlex
from statistics import median
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / ".builds" / "PlaybackTraces"
PLATFORMS = ("phone", "pad", "mac")
TEMPLATES = {
    "cpu": "Time Profiler",
    "memory": "Allocations",
    "leaks": "Leaks",
    "power": "Power Profiler",
    "activity": "Activity Monitor",
}
COLUMNS = [
    "平台", "用例", "网络组", "轮次", "状态", "设备型号", "系统版本", "提交", "构建", "策略版本", "规则版本",
    "日期", "样本代号", "画质", "备用线路", "首次文字ms", "首图ms", "索引ms", "首帧ms", "首次声音ms",
    "恢复ms", "进度偏差ms", "实播分钟", "物理内存MiB", "旧对象残留", "卡顿次数", "卡顿秒数", "流量MiB",
    "电量变化百分点", "能耗指标与单位", "热状态", "失败阶段", "复现步骤或不适用原因", "采集编号",
    "来源设置", "检查动作", "请求顺序", "索引来源", "文件来源", "文件ms", "缓存状态", "出口观测", "错误分类",
]

# Keep the cold attempt and its immediate retry paired. Only instructions
# are populated here. A planned source is never an observed result.
RULE_CHECKS = [
    ("故障注入", "自动（推荐）", "清除线路记录，前两入口不可达，核对第三入口"),
    ("故障注入", "自动（推荐）", "清除线路记录，前三入口不可达，记录首次结果"),
    ("故障注入", "自动（推荐）", "保持同一网络和故障，立即重试，核对未试入口"),
    *(("单入口", source, "恢复网络，只读检查索引与文件，核对来源不变")
      for source in ("仅 GitHub 原站", "GitCode", "jsDelivr", "gh-proxy", "ghfast")),
    ("自定义仓库", "自定义", "只用已有授权的测试仓库，核对未请求默认入口"),
]


def cases():
    for network in ("家庭宽带", "异网热点"):
        for number in range(1, 4):
            for case in ("N01", "N07"):
                yield case, network, number
    for number in (2, 3, 4, 5, 6, 8, 9, 10):
        if number == 3:
            for index, (group, _, _) in enumerate(RULE_CHECKS, 1):
                yield "N03", group, index
        else:
            yield f"N{number:02}", "故障注入", 1
    for condition in ("系统代理", "VPN", "指定代理"):
        yield "出口核对", condition, 1
    for name, count in (("切集", 30), ("主源断流", 10), ("备用失效", 10)):
        for number in range(1, count + 1):
            yield name, "授权夹具", number
    for minute in range(0, 181, 15):
        yield "连续播放", "固定网络", minute
    for case in ("备用开", "备用关", "锁屏", "耳机断开", "跨前后台", "画中画", "平台交互", "退出释放"):
        yield case, "固定网络", 1


def destination():
    folder = OUTPUT / datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    folder.mkdir(parents=True, mode=0o700, exist_ok=False)
    return folder


def planned_row(platform, case, network, index):
    row = [platform, case, network, index, "未测"] + [""] * (len(COLUMNS) - 5)
    if case == "N03":
        _, choice, action = RULE_CHECKS[index - 1]
        row[COLUMNS.index("来源设置")] = choice
        row[COLUMNS.index("检查动作")] = action
    if case == "连续播放":
        row[3] = f"{index} 分钟"
    if case in ("备用开", "备用关"):
        row[COLUMNS.index("备用线路")] = case[-1]
    return row


def sheets():
    folder = destination()
    for platform in PLATFORMS:
        with (folder / f"{platform}.csv").open("x", encoding="utf-8-sig", newline="") as output:
            writer = csv.writer(output)
            writer.writerow(COLUMNS)
            for case, network, index in cases():
                writer.writerow(planned_row(platform, case, network, index))
    print("待填记录表", folder.relative_to(ROOT))


STATES = ("通过", "失败", "未测", "不适用")


def summary(path, platform):
    # Only emit predefined labels, status counts and bounded numeric fields.
    # Do not echo file paths, device info, free text or arbitrary CSV values.
    planned = [planned_row(platform, *case) for case in cases()]
    labels = {}
    for row in planned:
        case = row[1]
        if case in ("N01", "N07", "出口核对"):
            case += " " + row[2]
        elif case == "N03":
            case += " " + str(row[3]) + " " + row[COLUMNS.index("来源设置")]
        labels[tuple(map(str, row[:4]))] = case
    groups = {name: Counter() for name in labels.values()}
    times, errors = [], []
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source, strict=True)
        if reader.fieldnames != COLUMNS:
            raise ValueError("columns")
        for row in reader:
            key = tuple(row[column] for column in COLUMNS[:4])
            state = row["状态"]
            if None in row or None in row.values() or key not in labels or state not in STATES:
                raise ValueError("row")
            group = labels.pop(key)
            if row["用例"] == "N03" and row["来源设置"] != RULE_CHECKS[int(row["轮次"]) - 1][1]:
                raise ValueError("source")
            groups[group][state] += 1
            if group == "主源断流" and state == "通过":
                for column, values in (("恢复ms", times), ("进度偏差ms", errors)):
                    if row[column].strip():
                        value = float(row[column])
                        if not math.isfinite(value) or abs(value) > 86400000 or (column == "恢复ms" and value < 0):
                            raise ValueError("measurement")
                        values.append(abs(value))
    if labels:
        raise ValueError("missing")
    lines = [f"## {platform}", "", "| 项目 | 通过 | 失败 | 未测 | 不适用 |", "| --- | --- | --- | --- | --- |"]
    for name, counts in groups.items():
        numbers = " | ".join(str(counts[state]) for state in STATES)
        lines.append(f"| {name} | {numbers} |")
    lines.append("")
    for name, label in (("主源断流", "主源恢复"), ("备用失效", "备用失效正确拒绝")):
        counts = groups[name]
        completed = counts["通过"] + counts["失败"]
        result = f"{counts['通过']}/{completed}" if completed else "未执行"
        lines.append(f"{label} {result}（计划 10 次）。")
    total = groups["主源断流"]["通过"]
    if times:
        lines.append(f"恢复耗时有 {len(times)}/{total} 个读数，中位 {median(times):g} ms，最慢 {max(times):g} ms。")
    if errors:
        lines.append(f"进度偏差有 {len(errors)}/{total} 个读数，最大绝对偏差 {max(errors):g} ms。")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description="三端播放采集。默认预览，不连接设备或启动应用。")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--sheets", action="store_true", help="生成三份待填 CSV")
    action.add_argument("--summary", type=Path, metavar="目录", help="只读汇总同一目录下的三张验收表")
    action.add_argument("--templates", action="store_true", help="列出本机 Instruments 模板")
    action.add_argument("--record", action="store_true", help="附加到已运行的 Kazumi")
    parser.add_argument("platform", choices=PLATFORMS, nargs="?")
    parser.add_argument("sample", choices=tuple(TEMPLATES), nargs="?")
    parser.add_argument("--seconds", type=int, default=120, help="单段 1 至 10800 秒，默认 120")
    parser.add_argument("--mac-debug", action="store_true", help="选择 Mac 调试进程 KazumiMac")
    args = parser.parse_args()
    os.umask(0o077)
    if args.sheets or args.templates or args.summary:
        if args.platform or args.sample or args.mac_debug:
            parser.error("操作验收表或列模板时请省略平台与采集选项。")
        if args.summary:
            reports = []
            for platform in PLATFORMS:
                try:
                    reports.append(summary(args.summary / f"{platform}.csv", platform))
                except (OSError, ValueError, csv.Error):
                    parser.error(f"请检查 {platform}.csv 的模板、行数、状态和数值，保留原表的前四列及 N03 的来源设置。")
            print("\n\n".join(reports))
            return 0
        if args.sheets:
            sheets()
            return 0
        return subprocess.run(["xcrun", "xctrace", "list", "templates"], check=False).returncode

    if not args.platform or not args.sample or not 1 <= args.seconds <= 10800:
        parser.error("请选择平台和模板，并指定有效的采样秒数。")
    mobile = args.platform != "mac"
    if mobile and args.mac_debug:
        parser.error("--mac-debug 只用于 Mac。")
    if not mobile and args.sample == "power":
        parser.error("Mac 请使用 activity 和系统能耗记录，移动端使用 Power Profiler。")
    command = ["xcrun", "xctrace", "record", "--template", TEMPLATES[args.sample]]
    if mobile:
        target = os.environ.get("KAZUMI_TRACE_DEVICE", "").strip()
        if args.record and (not target or target.startswith("-")):
            parser.error("请在本机设置 KAZUMI_TRACE_DEVICE 指定已配对的真机。")
        command.extend(["--device", target if args.record else "<本机环境变量>"])
    command.extend(["--attach", "KazumiMac" if args.mac_debug else "Kazumi",
                    "--time-limit", f"{args.seconds}s"])
    filename = f"{args.platform}-{args.sample}.trace"
    if not args.record:
        print("预览", " ".join(shlex.quote(part) for part in command + ["--output", filename]))
        return 0
    folder = destination()
    trace = folder / filename
    command.extend(["--output", str(trace)])
    print("仅在本机保存", trace.relative_to(ROOT), flush=True)
    result = subprocess.run(command, check=False)
    if result.returncode or not trace.exists():
        print("采集未完成。保留本机材料，本次不得计入通过。", file=sys.stderr)
        return result.returncode or 1
    print("采集完成，请在本机分析并填写去标识的统计结果。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
