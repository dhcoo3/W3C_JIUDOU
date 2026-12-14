"""汇总独立观察副本的六分钟匿名记录。不能判断目标理解、走位意图或兴趣。"""
import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

HEADER = r"BLIND BEGIN v=1 seed=(\d+) block=([1-9]) x=(-?\d+) y=(-?\d+)"
EVENT = r"EVENT (\d+\.\d\d) ([A-Z]+)(?: (.*))?"
END = r"BLIND END (\d+\.\d\d) (.+)"
SHAPES = {
    "MAP": r"\S+", "PING": r"[1-9] [a-z]+ (?:guardian|region)",
    "CAPTURE": r"[1-9] [a-z]+", "GUARDIAN": r"[1-9]",
    "BOSS": r"[1-9]", "KILL": r"[1-9]", "ELITE": r"[1-9]",
    "UPGRADE": r"\S+ \d+", "BRANCH": r"[12]", "DEATH": r"[1-3]",
    "REVIVE": "", "STATE": r"\d+ -?\d+ -?\d+ -?\d+ \d+(?:/\d+){5}",
}


def summarize(text):
    lines = text.splitlines()
    header = re.fullmatch(HEADER, lines[0]) if lines else None
    if not header or not 0 < int(header[1]) < 2147483647:
        raise ValueError("需要单人普通 1 后羿的原始盲测日志，排除脚本探针和错误局")
    events, samples = {}, {}
    end = re.fullmatch(END, lines[-1])
    last = 0
    for n, line in enumerate(lines[1:-1] if end else lines[1:], 2):
        match = re.fullmatch(EVENT, line)
        if not match:
            raise ValueError(f"第 {n} 行格式异常或混入多局")
        at, kind, detail = float(match[1]), match[2], match[3] or ""
        if kind not in SHAPES or not re.fullmatch(SHAPES[kind], detail) or not last <= at <= 360:
            raise ValueError(f"第 {n} 行事件或时间异常")
        last = at
        if kind == "STATE":
            if at in samples or (at != 1 and (at == 0 or at % 15)):
                raise ValueError(f"第 {n} 行采样时点重复或错误")
            level, hp, x, y, slots = detail.split()
            samples[at] = dict(level=int(level), hp=int(hp), x=int(x), y=int(y), slots=slots)
        else:
            events.setdefault(kind, []).append(dict(seconds=at, detail=detail))
    if not events.get("MAP"):
        raise ValueError("缺少初始九域")
    duration = float(end[1]) if end else last
    if not last <= duration <= 360 or (end and end[2] == "six_minutes" and duration != 360):
        raise ValueError("结束时间异常")
    missing = [t for t in [1, *range(15, 361, 15)] if t <= duration and t not in samples]
    status = "截断" if not end else ("缺少采样" if missing else ("满六分钟" if end[2] == "six_minutes" else "提前结算"))
    first = {k: v[0] for k, v in events.items()}
    capture = first.get("CAPTURE")
    ping = first.get("PING")
    return dict(seed=int(header[1]), block=int(header[2]), spawn=list(map(int, header.groups()[2:])),
                status=status, seconds=duration, reason=end[2] if end else None, missing=missing,
                ping_30s=bool(ping and ping["seconds"] <= 30), first_ping=ping,
                first_capture=capture, capture_90_120s=bool(capture and 90 <= capture["seconds"] <= 120),
                capture_by_180s=bool(capture and capture["seconds"] <= 180),
                wolf_kill=next((e["seconds"] for e in events.get("KILL", []) if e["detail"] == "1"), None),
                branch=first.get("BRANCH"), deaths=[e["seconds"] for e in events.get("DEATH", [])],
                final_state=samples.get(360), events=events)


def collect(files):
    seen, runs = set(), []
    for index, path in enumerate(files, 1):
        text = path.read_text(encoding="utf-8-sig")
        digest = hashlib.sha256(text.encode()).digest()
        if digest in seen:
            raise ValueError(f"第 {index} 份日志内容重复")
        seen.add(digest)
        runs.append(summarize(text))
    return {"说明": "以输入顺序编号。定位和占区仅表示游戏事件。理解、意图、是否得到提示与兴趣须另记。",
            "runs": runs}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    try:
        data = collect(args.logs)
        raw = json.dumps(data, ensure_ascii=False, indent=2)
        if args.report:
            with args.report.open("x", encoding="utf-8") as file:
                file.write(raw + "\n")
        else:
            print(raw)
        return int(any(r["status"] in ("截断", "缺少采样") for r in data["runs"]))
    except (ValueError, OSError) as error:
        print(str(error), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
