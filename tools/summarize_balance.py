"""普通 1 正常时钟 QA。--matrix 仅列出传给 build_opening_test.lua 的 case。
读取目录时只看 RunBalance*.txt，每局用唯一后缀。默认与 late-drops 分目录汇总。
--require-complete 要求 24 个自然结局，每英雄至少一胜、胜局 27–30 分、所有局空窗均不足 90 秒。
输出 JSON 含原始样本和分组中位数。此工具能检查日志一致性，不能证明操作者、引擎或包体真实性。
"""
import argparse
import itertools
import json
from pathlib import Path
from statistics import median

CASES = {
    f"Balance{hero}B{branch}S{seed}": (hero, branch, seed)
    for hero, branch, seed in itertools.product(
        ("H0N0", "H0W0", "H0B0", "H0E0"), (1, 2), (328732123, 107, 109)
    )
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def parse_fields(line):
    fields = dict(part.split("=", 1) for part in line.split()[1:])
    require(fields.pop("v") == "1", "不支持的日志版本")
    return fields


def gear_levels(raw):
    slots = raw.split("/")
    require(len(slots) == 6, "装备栏记录缺失")
    levels = []
    for slot in slots:
        if slot != "0":
            uid, level, rank, artifact = map(int, slot.split("."))
            require(uid > 0 and 1 <= level <= 5 and rank >= 0 and artifact in (0, 1), "装备字段无效")
            levels.append(level)
    return levels


def read_run(path):
    lines = path.read_text(encoding="utf-8-sig").splitlines()

    def single(prefix):
        matches = [line for line in lines if line.startswith(prefix)]
        require(len(matches) == 1, f"{prefix} 数量为 {len(matches)}")
        return matches[0]

    trial = parse_fields(single("JD_TRIAL "))
    end = parse_fields(single("JD_TRIAL_END "))
    drops = single("JD_DROPS ").split(" ", 1)[1]
    require(drops in ("default", "late-drops"), "不支持的掉落方案")
    case = f"Balance{trial['hero']}B{trial['branch']}S{trial['seed']}"
    require(case in CASES and single("BOOT ").startswith("BOOT " + case), "测试局标识不匹配")
    require(float(trial["interval"]) == 0.25 and trial["route"] == "thunder", "时钟或路线错误")
    require(end["failures"] == "0" and single("END SCENARIO ") == "END SCENARIO failures=0", "测试脚本异常")
    require(not any(line.startswith(("FAIL ", "QA controlled", "QA forced")) or "监听器异常" in line
                    for line in lines), "有脚本错误或受控场景标志")
    rows = [parse_fields(line) for line in lines if line.startswith("JD_BALANCE ")]

    def records(kind):
        return [row for row in rows if row["kind"] == kind]

    require(len(records("start")) == len(records("finish")) == 1, "缺失或重复开始、结算记录")
    start, finish = records("start")[0], records("finish")[0]
    require(start["seed"] == trial["seed"] == finish["seed"], "种子不一致")
    require(start["players"] == start["mode"] == start["level"] == "1", "非普通 1 单人")
    outcome = finish["outcome"]
    require(outcome in ("WIN", "WIPE", "TIMEOUT") and outcome == end["outcome"], "缺少自然结局")
    tick, kills = int(finish["tick"]), int(finish["kills"])
    require(0 < tick <= 7200 and (outcome != "TIMEOUT" or tick == 7200), "时钟不完整")
    idle, idle_start = int(end["maxIdleTicks"]), int(end["idleStart"])
    counts = {k: int(end[k]) for k in ("hits", "pickups", "captures", "moves")}
    require(int(end["ticks"]) == tick and idle >= 0 and 0 <= idle_start <= tick - idle,
            "空窗记录与时钟不一致")
    require(min(counts.values()) >= 0 and (sum(counts.values()) or idle == tick), "活动计数与空窗不一致")
    require((outcome == "WIN") == (kills == 9) and not records("projection_error"), "胜负或生命投影异常")
    expected = sorted({*range(720, tick + 1, 720), tick})
    for kind in ("player", "build", "sources", "army", "projection"):
        require([int(r["tick"]) for r in records(kind)] == expected, f"{kind} 快照缺失或重复")
    for row in records("player"):
        int(row["life"])
        require(row["hero"] == trial["hero"] and row["pid"] == "0", "英雄不匹配")
        require(row["branch"] in ("0", trial["branch"]), "进化分支不匹配")
    for row in records("build"):
        gear_levels(row["gear"])
    final = records("player")[-1]
    require(final["branch"] == trial["branch"] or outcome == "WIPE", "未选到指定分支")
    warnings = []
    if int(final["damage"]) == 0:
        warnings.append("未观测到有效伤害")
    if final["branch"] == "0":
        warnings.append("团灭前未触发分支")
    if int(end["spells"]) == 0:
        warnings.append("未观测到主动施法")
    ids = list(range(1, min(9, tick // 720) + 1))
    require([int(r["id"]) for r in records("boss_start")] == ids, "首领出生序列不完整")
    require(sorted(int(r["id"]) for r in records("boss_end")) == ids, "首领结局不完整")
    for row in records("boss_start"):
        require(int(row["id"]) * 720 == int(row["tick"]), "首领出生时刻不符")
        require(int(row["target"]) == int(row["actual"]), "首领生命读回不符")
    completed = [r for r in records("boss_end") if r["status"] == "kill"]
    require(len(completed) == kills, "首领击杀数不一致")
    for row in records("boss_end"):
        require(row["status"] in ("kill", "unfinished"), "首领状态错误")
        if row["status"] == "kill":
            require(int(row["first"]) >= int(row["spawn"]) and int(row["damage"]) > 0, "击杀缺少首伤")
        else:
            require(int(row["tick"]) == tick and int(row["remaining"]) > 0, "未击杀首领缺少终局生命")
        require(int(row["fight"]) == int(row["active"]) + int(row["shield"]), "护盾计时不符")
    return {
        "case": case, "path": str(path), "trial": trial, "outcome": outcome, "drops": drops,
        "activity": counts, "max_idle_s": idle / 4, "idle_start_s": idle_start / 4, "warnings": warnings,
        "seconds": tick / 4, "kills": kills, "spells": int(end["spells"]),
        "branch_reached": final["branch"] != "0", "records": rows,
    }


def gate_failures(runs):
    failures = []
    for hero in ("H0N0", "H0W0", "H0B0", "H0E0"):
        if not any(run["trial"]["hero"] == hero and run["outcome"] == "WIN" for run in runs):
            failures.append(f"{hero} 无胜局")
    for run in runs:
        if run["outcome"] == "WIN" and not 1620 <= run["seconds"] <= 1800:
            failures.append(f"{run['case']} 胜局时长 {run['seconds']} 秒不在 27–30 分钟内")
        if run["max_idle_s"] >= 90:
            failures.append(f"{run['case']} 从 {run['idle_start_s']} 秒起连续 {run['max_idle_s']} 秒无有效行动")
    return failures


def gear_summary(runs):
    # 只统计同一局两个时点都存活的英雄。gear 顺序为 uid.level.forgeRank.artifact。
    pairs = []
    for run in runs:
        alive = {int(row["tick"]) for row in run["records"]
                 if row["kind"] == "player" and int(row["life"]) > 0}
        if not {5040, 6480} <= alive:
            continue
        levels = {}
        for row in run["records"]:
            tick = int(row["tick"])
            if row["kind"] == "build" and tick in (5040, 6480):
                levels[tick] = gear_levels(row["gear"])
        pairs.append({"case": run["case"], "lv5_at_21": levels[5040].count(5),
                      "lv4plus_at_27": sum(level >= 4 for level in levels[6480])})
    fifth = median(p["lv5_at_21"] for p in pairs) if pairs else None
    fourth = median(p["lv4plus_at_27"] for p in pairs) if pairs else None
    return {"pairs": pairs, "count": len(pairs), "median_lv5_at_21": fifth, "median_lv4plus_at_27": fourth,
            "below_both_thresholds": fifth < 1 and fourth < 4 if pairs else None}


def group_summary(runs):
    result = []
    for hero, branch in sorted({CASES[r["case"]][:2] for r in runs}):
        subset = [r for r in runs if CASES[r["case"]][:2] == (hero, branch)]
        bosses = []
        for boss_id in range(1, 10):
            ends = [s for r in subset for s in r["records"]
                    if s["kind"] == "boss_end" and int(s["id"]) == boss_id]
            hits = [s for s in ends if int(s["first"]) >= 0]
            dead = [s for s in ends if s["status"] == "kill"]
            bosses.append({
                "id": boss_id, "spawned": len(ends), "engaged": len(hits), "killed": len(dead),
                "unfinished": len(ends) - len(dead), "not_spawned": len(subset) - len(ends),
                "median_delay_s": median(int(s["delay"]) for s in hits) / 4 if hits else None,
                "median_fight_to_kill_s": median(int(s["fight"]) for s in dead) / 4 if dead else None,
                "median_active_to_kill_s": median(int(s["active"]) for s in dead) / 4 if dead else None,
            })
        result.append({
            "hero": hero, "branch": branch, "runs": len(subset),
            "reached_branch": sum(r["branch_reached"] for r in subset),
            "outcomes": {key: sum(r["outcome"] == key for r in subset) for key in ("WIN", "WIPE", "TIMEOUT")},
            "median_kills": median(r["kills"] for r in subset), "bosses": bosses,
        })
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--matrix", action="store_true")
    parser.add_argument("--require-complete", action="store_true")
    parser.add_argument("--output", type=Path)
    parser.add_argument("paths", nargs="*", type=Path)
    args = parser.parse_args()
    if args.matrix:
        print(*CASES, sep="\n")
        return 0
    if not args.paths:
        parser.error("请指定 RunBalance*.txt 或日志目录")
    runs, errors, drops = {}, [], None
    for source in args.paths:
        for path in sorted(source.glob("RunBalance*.txt")) if source.is_dir() else [source]:
            try:
                run = read_run(path)
                if drops is None:
                    drops = run["drops"]
                require(run["drops"] == drops, "禁止混用 default 与 late-drops，请分目录汇总")
                require(run["case"] not in runs, "同一英雄、分支、种子出现两次，请按版本分目录")
                runs[run["case"]] = run
            except (OSError, KeyError, ValueError) as error:
                errors.append({"path": str(path), "error": str(error)})
    missing = sorted(set(CASES) - runs.keys())
    failures = gate_failures(runs.values())
    warnings = {r["case"]: r["warnings"] for r in runs.values() if r["warnings"]}
    data = {"accepted": len(runs), "missing": missing, "errors": errors, "warnings": warnings, "drops": drops,
            "passed": not (errors or missing or failures), "gate_failures": failures, "gear": gear_summary(runs.values()),
            "groups": group_summary(runs.values()), "runs": list(runs.values())}
    report = json.dumps(data, ensure_ascii=False, indent=2)
    if args.output:
        with args.output.open("x", encoding="utf-8") as stream:
            stream.write(report + "\n")
    else:
        print(report)
    return int(not runs or bool(errors) or args.require_complete and not data["passed"])


if __name__ == "__main__":
    raise SystemExit(main())
