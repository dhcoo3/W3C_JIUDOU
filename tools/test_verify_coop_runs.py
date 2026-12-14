"""从项目根运行 python tools/test_verify_coop_runs.py。所有输入均为合成文本，不充当联机证据。"""
from contextlib import redirect_stdout
from io import StringIO
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

if __package__:
    from . import verify_coop_runs as checker
else:
    import verify_coop_runs as checker


def fixture(local, seed=10, outcome="win", enhanced=True, run="R1", package="b"*64, first=12):
    # 采样频率、分隔符和六格装备格式沿用 runMode/pve.lua。非连续席位 0 和 3。
    reason, seconds, bosses = {"win": ("天灾尽灭，挑战胜利", 1672, 9),
                               "wipe": ("全队阵亡，挑战失败", 421, 1),
                               "timeout": ("时间耗尽，挑战失败", 1800, 8)}[outcome]
    def monsters(tick):
        return (f"seed={seed},tick={tick},tier={min(9,1+tick//720)},alive=447/27/1,"
                f"special=3/3,slots=486+3,hash={tick+365},specialPeak=8")

    def row(tick):
        awake = int(tick >= 4320)
        return (monsters(tick) + " 九域 ,thunder0,fire3,wisdom0,greed0,ice0,shadow0,chaos0,forge0,life0,0=,3="
                f" 进化 0:2:{awake},3:1:{awake} 天灾 3,777,0,0/2/0/99/0/2/1/,3/0/0/123/1///,temp=0/1,zones=0"
                " P0 Lv10 exp=120 gold=88 uid=101/0/0/0/0/0 P3 Lv9 exp=200 gold=92 uid=0/2/3/4/5/6")

    lines = [f"选将启动：参与玩家=2，本地玩家={local}，同步接口=true",
             "游戏模式已确定：category=PVE, mode=普通模式, level=1"]
    if enhanced:
        lines.append(f"COOP BEGIN v=1 run={run} map={package} local={local}")
    lines.append("PVE 刷怪状态摘要：" + monsters(12))
    if enhanced:
        lines.append("COOP SNAP first " + row(first))
    for tick in range(720, seconds*4+1, 720):
        lines.append("PVE 对照 " + row(tick))
        if enhanced and tick == 4320:
            lines.extend(["COOP SNAP awake=0 " + row(tick), "COOP SNAP awake=3 " + row(tick)])
    if enhanced:
        lines.append("COOP SNAP result " + row(seconds*4 + (0 if seconds == 1800 else 2)))
    lines.append(f"PVE 结算 {reason}，耗时 {seconds} 秒，Boss {bosses}/9")
    return "\n".join(lines) + "\n"


def change(text, mark, old, new):
    lines = text.splitlines()
    index = next(i for i, line in enumerate(lines) if mark in line)
    assert old in lines[index]
    lines[index] = lines[index].replace(old, new)
    return "\n".join(lines) + "\n"


class CoopTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.host, self.guest = fixture(0), fixture(3)

    def pair(self, key="", **kwargs):
        return self.log(key+"a", fixture(0, **kwargs)), self.log(key+"b", fixture(3, **kwargs))

    def log(self, key, text, encoding="utf-8"):
        path = self.root / (key + ".log")
        path.write_bytes(text.encode(encoding))
        return path

    def test_legacy_coverage(self):
        paths = self.pair(enhanced=False)
        answer = checker.verify(paths)
        self.assertTrue(answer["logs_ok"])
        self.assertEqual(answer["scope"], "one_pair")
        self.assertEqual(answer["runs"][0]["ticks"], list(range(720,6481,720)))
        self.assertIn("普通日志", answer["manual_review"])
        self.assertFalse(checker.verify(paths, True)["logs_ok"])

    def test_extra_and_time_rounding(self):
        for outcome in ("win", "timeout", "wipe"):
            pair = self.pair(outcome=outcome, first=13)
            result = checker.verify(pair, True)
            self.assertTrue(result["logs_ok"], result)
            self.assertEqual(result["runs"][0]["outcome"], outcome)

    def test_encodings_and_prefixes(self):
        for enc in ("utf-8-sig", "utf-16", "gb18030"):
            paths = [self.log("a", self.host, enc), self.log("b", self.guest.replace("\n", "\n[10:30] "), enc)]
            self.assertTrue(checker.verify(paths)["logs_ok"])

    def test_first_difference(self):
        pairs = [("hash=1805", "hash=101", "hash"), ("fire3", "fire5", "九域"),
                 ("0:2:0", "0:1:0", "进化"), ("3,777", "3,778", "天灾"),
                 ("Lv10", "Lv11", "P0.level"), ("exp=120", "exp=101", "P0.exp"),
                 ("gold=92", "gold=91", "P3.gold"), ("uid=0/2", "uid=0/7", "P3.uid")]
        for old, new, field in pairs:
            with self.subTest(field=field):
                guest = change(self.guest, "tick=1440,", old, new)
                guest = change(guest, "tick=2160,", "fire3", "fire7")
                result = checker.verify([self.log("a", self.host), self.log("b", guest)])
                self.assertFalse(result["logs_ok"])
                issue = result["runs"][0]["first_difference"]
                self.assertEqual((issue["tick"], issue["field"]), ("1440", field))

    def test_header_and_snapshots_compared(self):
        cases = [(fixture(3, seed=11), "seed"), (fixture(3, run="R2"), "run"),
                 (fixture(3, package="a"*64), "map"),
                 (change(self.guest, "SNAP awake=3", "fire3", "fire7"), "九域"),
                 (change(self.guest, "SNAP result", "exp=200", "exp=300"), "P3.exp")]
        for guest, field in cases:
            result = checker.verify([self.log("a", self.host), self.log("b", guest)])
            self.assertEqual(result["runs"][0]["first_difference"]["field"], field)

    def test_incomplete_duplicate_and_invalid(self):
        sample = next(line for line in self.guest.splitlines(True) if "tick=1440," in line)
        for text in (self.host, fixture(3, first=14), self.guest.replace("参与玩家=2", "参与玩家=1"),
                     self.guest.replace("同步接口=true", "同步接口=false"),
                     self.guest.replace("P3 Lv9", "P0 Lv9"), self.guest.replace("0/2/3/4/5/6", "0/2/3/4/5"),
                     self.guest.replace("0=,3=", "0=,0="), self.guest.replace("3/0/0/123/1///", ""),
                     self.guest.replace("COOP SNAP awake=3", "removed"), self.guest.replace("COOP SNAP result", "removed"),
                     self.guest.replace("SNAP first", "SNAP unknown"), self.guest + "SNAPSHOT FAILED",
                     self.guest.replace("COOP BEGIN", "COOP INVALID"), self.guest.replace("local=3", "local=0"),
                     self.guest.replace("PVE 结算", "removed"), self.guest.replace("秒，Boss 9", "秒，Boss 8"),
                     self.guest.replace("tick=6690", "tick=6687"), self.guest.replace("seed=10,tick=720,", "seed=99,tick=720,"),
                     self.guest.replace(sample, sample*2), self.guest.replace(sample, ""),
                     self.guest.replace("PVE 对照", "removed"), self.guest + "[ERROR] ...\n",
                     self.guest + self.guest, "stack traceback:\n" + self.guest):
            with self.subTest(text=text[:80]):
                result = checker.verify([self.log("a", self.host), self.log("b", text)])
                self.assertEqual(result["runs"][0]["status"], "invalid", result)

    def test_series(self):
        pair1 = self.pair("1")
        pair2 = self.pair("2", run="R2", seed=12)
        pair3 = self.pair("3", run="R3", outcome="timeout")
        self.assertTrue(checker.verify(pair1 + pair2 + pair3, True)["logs_ok"])
        self.assertFalse(checker.verify(pair1 + pair1[::-1] + pair3)["logs_ok"])
        for kwargs in ({"seed": 42, "run":"R3"}, {"run":"R2", "outcome":"wipe"},
                       {"package":"c"*64, "run":"R3", "outcome":"wipe"}):
            self.assertFalse(checker.verify(pair1 + pair2 + self.pair("4", **kwargs))["logs_ok"])
        with self.assertRaises(ValueError):
            checker.verify(pair1 + pair2)

    def test_cli(self):
        paths = self.pair()
        dest = self.root / "report.json"
        with redirect_stdout(StringIO()):
            self.assertEqual(checker.main([*map(str, paths), "--require-enhanced", "--report", str(dest)]), 0)
            self.assertTrue(json.loads(dest.read_text(encoding="utf-8"))["logs_ok"])
            self.assertEqual(checker.main([str(paths[0]), str(paths[0])]), 1)

    def test_map_and_series_cli(self):
        path = self.root / "test.w3x"
        path.write_bytes(b"test fixture")
        hash_value = hashlib.sha256(path.read_bytes()).hexdigest()
        logs = []
        for i, outcome in enumerate(("win", "wipe", "timeout")):
            logs.extend(self.pair(str(i), run=f"coop-{i}", outcome=outcome, package=hash_value.upper()))
        args = [*map(str, logs), "--require-enhanced", "--map", str(path)]
        with redirect_stdout(StringIO()) as output:
            self.assertEqual(checker.main(args), 0)
        result = json.loads(output.getvalue())
        self.assertEqual((result["matched_wins"], result["matched_losses"]), (1, 2))
        self.assertEqual(result["map_sha256"], hash_value)
        path.write_bytes(b"changed")
        with redirect_stdout(StringIO()):
            self.assertEqual(checker.main(args), 1)
        self.assertFalse(checker.verify(logs, map_path=self.root / "missing")["logs_ok"])


if __name__ == "__main__":
    unittest.main()
