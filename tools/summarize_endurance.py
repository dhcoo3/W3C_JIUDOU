"""Review a completed Endurance QA run, including potential 90-second stationary periods."""
import argparse
from pathlib import Path
import re
import sys


def analyze(raw):
    if len(re.findall(r"^BOOT Endurance\w*", raw, re.M)) != 1 or re.search(
            r"^FAIL runtime|\[ERROR\]|stack traceback:", raw, re.M):
        raise ValueError("需要无运行异常的单局 Endurance 日志")
    results = re.findall(r"^RESULT ([\d.]+) kills=(\d+) (.+)$", raw, re.M)
    if len(results) != 1 or raw.count("END SCENARIO failures=") != 1:
        raise ValueError("缺少唯一结算记录")
    seconds, kills, reason = results[0]
    duration = float(seconds)
    if not 0 < duration <= 1800 or f"PVE 结算 {reason}，耗时 {int(duration)} 秒，Boss {kills}/9" not in raw:
        raise ValueError("结算不一致")
    samples = {}
    for m in re.finditer(r"^SAMPLE (\d+) lv=(\d+) xp=\d+ hp=(\d+) x=(-?\d+) y=(-?\d+) gold=(\d+) mp=(\d+) "
                         r"skills=\d+ spells=(\d+) fps=\S+ ([^,]*),", raw, re.M):
        t, level, hp, x, y, gold, mana, casts = map(int, m.groups()[:-1])
        samples[t] = (level, hp, x, y, gold, mana, casts, m[9])
    if not samples or any(t not in samples for t in range(15, int(duration), 15)):
        raise ValueError("缺少 15 秒状态采样")
    checkpoints = {}
    for m in re.finditer(r"^PVE 对照 seed=(\d+),tick=(\d+),.*? P0 Lv\d+ exp=\d+ gold=\d+ uid=([\d/]+)$", raw, re.M):
        checkpoints[int(m[2]) // 4] = m[3]
    if any(t not in checkpoints for t in range(180, int(duration), 180)):
        raise ValueError("缺少 180 秒对照")
    events = re.findall(r"^KILL (\d+) ([\d.]+)$", raw, re.M)
    if len(set(k for k, _ in events)) != int(kills):
        raise ValueError("首领事件与结算不一致")
    revives = re.findall(r"^REVIVE ([\d.]+)$", raw, re.M)
    sales = re.findall(r"^SALE ([\d.]+) (\w+)", raw, re.M)
    passed = 1620 <= duration <= 1800 and kills == "9" and reason == "天灾尽灭，挑战胜利"
    output = [f"**{reason}**　{duration:g} 秒，击杀 {kills}/9，27–30 分钟胜利目标{'达成' if passed else '未达成'}。",
              "", "首领击杀时刻（秒）　" + ("、".join(f"{k} 区 {v}" for k, v in events) or "无"),
              "", "复活时刻（秒）　" + ("、".join(revives) or "无"),
              "", f"商店成交 {len(sales)} 次。商品按自动脚本请求记录，装备实例按对照帧核实。",
              "", "| 秒 | 等级 | 生命 / 法力 | 金币 | 累计施法 | 占区顺序 | 装备 UID |",
              "| --- | --- | --- | --- | --- | --- | --- |"]
    for t in sorted(set(checkpoints) | {max(samples)}):
        lv, hp, x, y, gold, mana, casts, route = samples[t]
        output.append(f"| {t} | {lv} | {hp} / {mana} | {gold} | {casts} | {route or '无'} | {checkpoints.get(t, '非对照帧')} |")
    windows = []
    for t in range(15, max(samples)-89, 15):
        x, y = samples[t][2:4]
        if all(s[1] > 0 and (s[2]-x)**2 + (s[3]-y)**2 <= 400**2
               for s in (samples[n] for n in range(t, t+91, 15))):
            if windows and windows[-1][1] >= t:
                windows[-1][1] = t+90
            else:
                windows.append([t, t+90])
    output += ["", "连续 90 秒小范围活动候选　" + ("、".join(f"{a}–{b} 秒" for a, b in windows) or "无"),
               "", "每 15 秒采样，连续 7 次存活且位置距窗口首点不超过 400，重合窗口合并。仍需核对期间的选择和战斗。"]
    failures = re.findall(r"^FAIL (.+)$", raw, re.M)
    if failures:
        output.extend(["", "未通过的脚本断言　" + "、".join(failures)])
    return "\n".join(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        print(analyze(args.log.read_text(encoding="utf-8-sig")))
    except (OSError, ValueError, KeyError) as error:
        sys.exit(str(error))
