"""检查九斗 PVE 双人对局日志。每端每局单独一份，保留选将、首波、周期和结算记录。

    python tools/verify_coop_runs.py A1.log B1.log
    python tools/verify_coop_runs.py A1.log B1.log A2.log B2.log A3.log B3.log --report report.json

联机验收版额外使用 --require-enhanced 检查 COOP BEGIN 包号、局号和 COOP SNAP 快照。
0 仅表示给定日志的采样相符，1 表示分歧或证据不足，2 表示命令行错误。
不从首尾时间推断两个采样点之间的首次失同步时刻。
"""
import argparse
import codecs
import hashlib
import json
from pathlib import Path
import re
import sys


INTERVAL = 720  # 每 0.25 秒一帧，每 180 秒一条完整记录
MONSTER = (
    r"seed=(?P<seed>\d+),tick=(?P<tick>\d+),tier=(?P<tier>\d+),"
    r"alive=(?P<alive>\d+/\d+/\d+),special=(?P<special>\d+/\d+),"
    r"slots=(?P<slots>\d+\+\d+),hash=(?P<hash>\d+),specialPeak=(?P<specialPeak>\d+)"
)
SAMPLE = MONSTER + r"\s+九域\s+(\S+)\s+进化\s+(\S+)\s+天灾\s+(\S+)\s+(.+)"
PLAYER = re.compile(r"P([0-9]) Lv(\d+) exp=(\d+) gold=(\d+) uid=(\d+(?:/\d+){5})")
START = "选将启动：参与玩家="
MODE = "游戏模式已确定："
FIRST = "PVE 刷怪状态摘要："
CHECK = "PVE 对照"
END = "PVE 结算"
BEGIN = "COOP BEGIN"
SNAP = "COOP SNAP"
MARKER = re.compile("|".join(map(re.escape, [START, MODE, FIRST, CHECK, END, BEGIN, SNAP])))
FAILURE = re.compile(r"\[ERROR\]|stack traceback:|fatal error|^FAIL\b|failures=[1-9]|PVE smoke OK"
                     r"|COOP INVALID|SNAPSHOT FAILED|^PROBE\b", re.I)
ELEMENTS = {"thunder", "fire", "ice", "life", "wisdom", "chaos", "greed", "shadow", "forge"}
OUTCOMES = {"天灾尽灭，挑战胜利": "win", "全队阵亡，挑战失败": "wipe", "时间耗尽，挑战失败": "timeout"}
LIMITS = "日志无法独立证明包哈希来源、双机真人、连续性、未记录的掉线与帧率。"
LEGACY = "普通日志仅核对首波怪物、每 720 帧完整摘要和最终结果。缺少包号及独立觉醒与结算快照。"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def decode(data):
    if data.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE)):
        return data.decode("utf-16")
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        return data.decode("gb18030")


def parse(pattern, value, label):
    m = re.fullmatch(pattern, value)
    require(m, f"{label}格式错误或不完整")
    return m


def check_rows(ids, rows, pattern, label):
    actual = [parse(pattern, row, label)[1] for row in rows]
    require(actual == ids, f"{label}玩家重复、缺失或顺序不符 {actual}，应为 {ids}")


def sample(value, ids):
    m = parse(SAMPLE, value, "PVE 对照")
    row = m.groupdict()
    domain, growth, disaster, players = m.groups()[-4:]
    if players.startswith("突破 "):
        growth_info = parse(r"突破 (\S+) 锻造 (\S+) 奇遇 (\S+) (.+)", players, "成长摘要")
        row.update({"突破": growth_info[1], "锻造": growth_info[2], "奇遇": growth_info[3]})
        players = growth_info[4]
    parts = domain.split(",")
    require(len(parts) == 12, "九域须含路线、九区和两名玩家")
    parse(r"(?:[1-9](?:-[1-9]){0,8})?", parts[0], "路线")
    zones = [parse(r"([a-z]+)\d+[gc]?", part, "区域")[1] for part in parts[1:10]]
    require(set(zones) == ELEMENTS, "区域缺失或重复")
    check_rows(ids, parts[10:], r"(\d)=(?:[1-9](?:-[1-9])?)?", "祝福")
    check_rows(ids, growth.split(","), r"(\d):[012]:[01]", "进化")
    parts = disaster.split(",")
    require(len(parts) in (7, 8), "天灾摘要不完整")
    parse(r"\d+,\d+,[01]", ",".join(parts[:3]), "天灾状态")
    check_rows(ids, parts[3:5], r"(\d)/\d+/\d+/\d+/\d+/[1-8]{0,3}/[1-6]{0,2}/(?:[1-6]{3})?", "天灾")
    parse(r"temp=\d+/\d+,zones=\d+(?:,final=[123](?:/shield|/rage)?)?", ",".join(parts[5:]), "临时单位和危险区")
    row.update({"九域": domain, "进化": growth, "天灾": disaster})
    player_rows = re.split(r"\s+(?=P\d)", players)
    check_rows(ids, player_rows, PLAYER, "等级、经验、金币或六格 UID")
    for text in player_rows:
        player, level, xp, gold, uid = PLAYER.fullmatch(text).groups()
        for field, value in zip(("level", "exp", "gold", "uid"), (level, xp, gold, uid)):
            row[f"P{player}.{field}"] = value
    return row


def snapshots(run):
    frames = [(int(row["tick"]), "checkpoint", row) for row in run["rows"]]
    frames.extend((int(row["tick"]), key, row) for key, row in run["extra"].items())
    return sorted(frames, key=lambda entry: entry[:2])


def check_extra(header, local_id, first, extra, rows, elapsed):
    require(header["local"] == local_id, "COOP BEGIN 与选将本地玩家不同")
    require("first" in extra and "result" in extra, "缺少首波或结算独立快照")
    require(int(extra["first"]["tick"]) - int(first["tick"]) in (0, 1), "首波快照须在首波同帧或下一帧")
    require(int(extra["result"]["tick"]) // 4 == elapsed, "结算快照帧与耗时不符")
    # 同一帧可同时包含两人的觉醒、周期快照和结算。每名玩家只标一次。
    awakened = {}
    for tick, phase, row in snapshots({"rows": rows, "extra": extra}):
        for player, active in re.findall(r"(\d):[012]:([01])", row["进化"]):
            if active == "1":
                awakened.setdefault("awake=" + player, tick)
            else:
                require("awake=" + player not in awakened, f"tick={tick} P{player} 觉醒状态回退")
    provided = {key: int(row["tick"]) for key, row in extra.items() if key.startswith("awake=")}
    require(provided == awakened, f"首次觉醒快照缺失或帧错误，期望 {awakened}，收到 {provided}")


def parse_log(text, path):
    local_id, mode, first, result = None, None, None, None
    header, extra, ids, previous_tick = None, {}, None, -1
    rows = []
    boots = 0
    number = 0
    try:
        for number, line in enumerate(text.splitlines(), 1):
            if line.startswith("BOOT "):
                boots += 1
                require(boots == 1 and local_id is None, "重复启动")
            require(not FAILURE.search(line), "发现运行错误或模拟测试输出")
            found = MARKER.search(line)
            if not found:
                continue
            key, value = found[0], line[found.end():].strip()
            require(result is None, "结算后仍有对局记录，检查重复结算或混入其他场次")
            if key == BEGIN:
                require(header is None and first is None, "联机文件头重复或晚于首波")
                header = parse(r"v=1 run=(?P<run>[A-Za-z0-9_.-]{1,64}) map=(?P<map>[a-fA-F0-9]{64}) local=(?P<local>\d)",
                               value, "COOP BEGIN").groupdict()
                header["map"] = header["map"].lower()
            elif key == START:
                require(local_id is None, "重复选将")
                count, local_id, synced = parse(r"(\d+)，本地玩家=(\d)，同步接口=(true|false)", value, "选将").groups()
                require(count == "2" and synced == "true", "要求双人对局且开启同步接口")
            elif key == MODE:
                require(local_id is not None and mode is None, "选将记录缺失或模式重复")
                parse(r"category=PVE, mode=(普通|困难)模式, level=(?:[1-9]|10)", value, "PVE 模式")
                mode = value
            elif key == FIRST:
                require(mode is not None and first is None, "缺少模式或首波摘要重复")
                first = parse(MONSTER, value, "首波").groupdict()
                require(0 <= int(first["tick"]) < INTERVAL, "首波时点错误")
                require(1 <= int(first["seed"]) <= 2147483646, "种子越界")
            elif key in (CHECK, SNAP):
                require(first is not None, "缺少首波刷怪状态摘要")
                require("result" not in extra, "结算快照后仍有采样")
                if key == SNAP:
                    require(header, "独立快照缺少 COOP BEGIN")
                    phase, value = parse(r"(first|awake=\d|result)\s+(.+)", value, "COOP SNAP").groups()
                    require(phase not in extra, f"独立快照重复 {phase}")
                if not ids:
                    ids = re.findall(r"\bP(\d) Lv", value)
                    require(len(ids) == 2 and ids[0] == "0" and ids[1] != "0" and local_id in ids,
                            "必须包含房主和另一位玩家，且本地玩家在席")
                row = sample(value, ids)
                tick = int(row["tick"])
                require(previous_tick <= tick <= 7200, f"乱序或越界 tick={tick}")
                previous_tick = tick
                require(row["seed"] == first["seed"], f"tick={tick} 局内种子变化")
                if key == CHECK:
                    expected = (len(rows) + 1) * INTERVAL
                    require(tick == expected, f"重复、乱序或缺帧，期望 tick={expected}，收到 {tick}")
                    rows.append(row)
                else:
                    extra[phase] = row
            elif key == END:
                reason, elapsed, killed = parse(r"(.+)，耗时 (\d+) 秒，Boss (\d+)/9", value, "结算").groups()
                require(reason in OUTCOMES, f"中止或未知结算 {reason}")
                elapsed, killed = int(elapsed), int(killed)
                require(first and (rows or extra), "不足一次完整对照，无法核对双人进度")
                if header:
                    check_extra(header, local_id, first, extra, rows, elapsed)
                require(0 < elapsed <= 1800 and len(rows) == elapsed*4 // INTERVAL,
                        f"结算时长 {elapsed} 秒，需 {elapsed*4//INTERVAL} 帧记录，实际 {len(rows)}")
                outcome = OUTCOMES[reason]
                require(killed <= min(9, elapsed//180) and (killed == 9) == (outcome == "win"),
                        "首领击杀与时间或胜负不符")
                require(outcome != "timeout" or elapsed == 1800, "超时时长不符")
                result = {"outcome": outcome, "seconds": elapsed, "bosses": killed}
        require(result is not None, "缺少完整结算记录")
    except ValueError as exc:
        raise ValueError(f"{path}:{number} {exc}") from exc
    return {"local": local_id, "ids": ids, "mode": mode, "first": first, "rows": rows,
            "header": header, "extra": extra, "result": result}


def first_difference(a, b):
    def difference(phase, left, right):
        for key in sorted(left.keys() | right.keys()):
            if key not in left or key not in right:
                return {"phase": phase, "tick": left.get("tick"), "field": key, "a": left.get(key), "b": right.get(key)}
            value = left[key]
            if value != right[key]:
                return {"phase": phase, "tick": left.get("tick"), "field": key,
                        "a": value, "b": right[key]}

    def identity(run):
        header = run["header"] or {}
        return {"ids": run["ids"], "mode": run["mode"], "map": header.get("map"), "run": header.get("run")}

    issue = difference("start", identity(a), identity(b)) or difference("first_wave", a["first"], b["first"])
    if issue:
        return issue
    left = {(tick, phase): row for tick, phase, row in snapshots(a)}
    right = {(tick, phase): row for tick, phase, row in snapshots(b)}
    for tick, phase in sorted(left.keys() | right.keys()):
        x, y = left.get((tick, phase)), right.get((tick, phase))
        if not x or not y:
            return {"phase": phase, "tick": str(tick), "field": "present", "a": bool(x), "b": bool(y)}
        issue = difference(phase, x, y)
        if issue:
            return issue
    return difference("result", a["result"], b["result"])


def verify(paths, require_enhanced=False, map_path=None):
    require(len(paths) in (2, 6), "需要一对或三对日志，每局连续给出两端路径")
    series = len(paths) == 6
    rounds, problems, evidence = [], [], set()
    expected_hash = None
    if map_path:
        try:
            expected_hash = hashlib.sha256(map_path.read_bytes()).hexdigest()
        except OSError as exc:
            problems.append(str(exc))
    for i in range(0, len(paths), 2):
        pair = paths[i:i+2]
        report = {"files": [str(p) for p in pair], "status": "invalid"}
        rounds.append(report)
        try:
            records = []
            for path in pair:
                data = path.read_bytes()
                records.append(parse_log(decode(data), path))
            a, b = records
            require(a["local"] != b["local"], "两端本地玩家相同，不能比对自身")
            require(bool(a["header"]) == bool(b["header"]), "两端日志版本不同")
            require(not (require_enhanced or map_path) or a["header"], "需要增强日志 COOP BEGIN")
            report.update(players=[a["local"], b["local"]], seeds=[a["first"]["seed"], b["first"]["seed"]])
            if a["header"]:
                report.update(run=a["header"]["run"], map=a["header"]["map"],
                              snapshots={key: int(row["tick"]) for key, row in a["extra"].items()})
            issue = first_difference(a, b)
            if issue:
                report.update(status="different", first_difference=issue)
                continue
            require(not expected_hash or a["header"]["map"] == expected_hash, "日志包号与指定地图 SHA-256 不同")
            # 同种子可用于重跑。按采样数据去重，复制日志或仅交换端点不增加局数。
            signature = hashlib.sha256(json.dumps([a[k] for k in ("mode", "first", "rows", "extra", "result")],
                                                  sort_keys=True, ensure_ascii=False).encode()).hexdigest()
            require(signature not in evidence, "与前一局的采样记录完全相同，缺少独立场次证据")
            evidence.add(signature)
            report.update(status="matched", mode=a["mode"], first_wave_tick=a["first"]["tick"],
                          ticks=[int(row["tick"]) for row in a["rows"]],
                          special_peak=max(int(row["specialPeak"]) for _, _, row in snapshots(a)),
                          **a["result"])
        except (OSError, ValueError) as exc:
            report["error"] = str(exc)
    complete = all(item["status"] == "matched" for item in rounds)
    enhanced = all("map" in item for item in rounds)
    wins = sum(item.get("outcome") == "win" for item in rounds)
    losses = sum(item.get("outcome") in ("wipe", "timeout") for item in rounds)
    if series and complete:
        if len({item.get("map") for item in rounds}) != 1:
            problems.append("三局使用了不同包或日志版本")
        if enhanced and len({item["run"] for item in rounds}) != 3:
            problems.append("三局须有不同局号")
        if wins not in (1, 2):
            problems.append("双人三局须至少一胜一负")
    limits = "" if enhanced else LEGACY
    if enhanced and not expected_hash:
        limits += "未提供地图文件，仅核对双方声明的包号。"
    return {"logs_ok": complete and not problems, "scope": "three_pairs" if series else "one_pair",
            "map_sha256": expected_hash, "matched_wins": wins, "matched_losses": losses,
            "runs": rounds, "problems": problems, "manual_review": limits + LIMITS}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("logs", nargs="+", type=Path, help="按 A1 B1 [A2 B2 A3 B3] 排列")
    parser.add_argument("--report", type=Path, help="写入新的 UTF-8 JSON 文件")
    parser.add_argument("--require-enhanced", action="store_true", help="要求具备包哈希、局号和独立快照")
    parser.add_argument("--map", type=Path, help="计算地图文件 SHA-256 并核对每份增强日志")
    args = parser.parse_args(argv)
    if len(args.logs) not in (2, 6):
        parser.error("仅支持一对或三对日志")
    results = verify(args.logs, args.require_enhanced, args.map)
    output = json.dumps(results, indent=2, ensure_ascii=False)
    print(output)
    if args.report:
        try:
            with args.report.open("x", encoding="utf-8") as stream:
                print(output, file=stream)
        except OSError as exc:
            parser.error(str(exc))
    return 0 if results["logs_ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
