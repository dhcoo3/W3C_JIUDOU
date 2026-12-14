"""仅用内存中的合成样本测试汇总规则，不写入实机验收目录。"""
import unittest
from contextlib import redirect_stdout
from io import StringIO
import json
from unittest.mock import Mock, patch

from summarize_balance import CASES, gate_failures, gear_summary, group_summary, main, read_run


def fixture(case, outcome="TIMEOUT"):
    hero, branch, seed = CASES[case]
    end = {"TIMEOUT": 7200, "WIN": 6550, "WIPE": 612}[outcome]
    lines = [f"BOOT {case}", "JD_DROPS default",
             f"JD_TRIAL v=1 hero={hero} branch={branch} seed={seed} interval=0.25 route=thunder"]

    def event(kind, tick, fields=""):
        lines.append(f"JD_BALANCE v=1 kind={kind} tick={tick} {fields}")

    event("start", 0, f"seed={seed} mode=1 level=1 players=1")
    kills = 0
    for tick in sorted({*range(720, end + 1, 720), end}):
        if tick % 720 == 0 and tick < 7200:
            i = tick // 720
            event("boss_start", tick, f"id={i} actual=100 target=100")
            if i < 9 or outcome == "WIN":
                kills += 1
                event("boss_end", tick + 40, f"id={i} status=kill first={tick+4} spawn={tick} damage=100"
                      " delay=4 fight=36 active=32 shield=4")
            else:
                event("boss_end", end, "id=9 status=unfinished first=-1 remaining=100 fight=0 active=0 shield=0")
        event("player", tick, f"hero={hero} branch={branch if tick > 720 else 0} pid=0 damage=1000 life=300")
        event("build", tick, "gear=1.4.0.0/2.3.0.0/0/0/0/0")
        for kind in ("army", "projection", "sources"):
            event(kind, tick)
    event("finish", end, f"seed={seed} kills={kills} outcome={outcome}")
    lines.extend([f"JD_TRIAL_END v=1 outcome={outcome} spells=1 failures=0 ticks={end}"
                  " maxIdleTicks=359 idleStart=0 hits=30 pickups=1 captures=1 moves=25", "END SCENARIO failures=0"])
    return "\n".join(lines)


def parse(text):
    path = Mock()
    path.read_text.return_value = text
    return read_run(path)


class SummaryTests(unittest.TestCase):
    def test_matrix(self):
        self.assertEqual(len(CASES), 24)
        runs = [parse(fixture(case, {"107": "WIPE", "109": "WIN"}.get(str(seed), "TIMEOUT")))
                for case, (_, _, seed) in CASES.items()]
        groups = group_summary(runs)
        self.assertEqual(gate_failures(runs), [])
        self.assertEqual(gear_summary(runs)["count"], 16)
        self.assertEqual(len(groups), 8)
        for group in groups:
            self.assertEqual(group["outcomes"], {"TIMEOUT": 1, "WIN": 1, "WIPE": 1})
            self.assertEqual(group["reached_branch"], 2)
            self.assertEqual(group["bosses"][-1], {
                "id": 9, "spawned": 2, "engaged": 1, "killed": 1, "unfinished": 1, "not_spawned": 1,
                "median_delay_s": 1, "median_fight_to_kill_s": 9, "median_active_to_kill_s": 8,
            })

    def test_idle_and_early_wipe(self):
        sample = fixture("BalanceH0N0B1S107", "WIPE").replace("damage=1000", "damage=0").replace("hits=30", "hits=0")
        run = parse(sample.replace("maxIdleTicks=359", "maxIdleTicks=360"))
        self.assertTrue(run["warnings"])
        self.assertEqual(len(gate_failures([run])), 5)
        self.assertIsNone(gear_summary([run])["below_both_thresholds"])
        winner = parse(fixture("BalanceH0N0B2S109", "WIN"))
        for duration in (1619, 1620, 1800, 1801):
            winner["seconds"] = duration
            self.assertEqual(len(gate_failures([winner])), 3 if 1620 <= duration <= 1800 else 4)

    def test_equipment_pairs(self):
        sample = fixture("BalanceH0N0B1S107")
        self.assertTrue(gear_summary([parse(sample)])["below_both_thresholds"])
        for gear in ("1.5.0.0/0/0/0/0/0", "1.4.0.0/2.4.0.0/3.4.1.0/4.4.2.0/0/0"):
            changed = parse(sample.replace("1.4.0.0/2.3.0.0/0/0/0/0", gear))
            self.assertFalse(gear_summary([changed])["below_both_thresholds"])
        unavailable = parse(sample.replace("life=300", "life=0"))
        self.assertEqual(gear_summary([unavailable])["count"], 0)

    def test_matrix_cli(self):
        runs = [parse(fixture(case, "WIN")) for case in CASES]
        def check(expected):
            output = StringIO()
            with patch("sys.argv", ["summary", "--require-complete", *CASES]), \
                 patch("summarize_balance.read_run", side_effect=runs), redirect_stdout(output):
                self.assertEqual(main(), expected)
            return json.loads(output.getvalue())
        self.assertTrue(check(0)["passed"])
        runs[0]["max_idle_s"] = 90
        self.assertTrue(check(1)["gate_failures"])
        runs[-1]["drops"] = "late-drops"
        self.assertIn("禁止混用", check(1)["errors"][0]["error"])

    def test_reject_contaminated_runs(self):
        sample = fixture("BalanceH0N0B1S107")
        for text in (sample + "\n" + sample, sample + "\nQA forced",
                     sample.replace("interval=0.25", "interval=0.03125"),
                     sample.replace("actual=100", "actual=10"),
                     sample.replace("JD_DROPS default", "JD_DROPS other"),
                     sample.replace("maxIdleTicks=359", "maxIdleTicks=99999"),
                     sample.replace("1.4.0.0", "1.4"),
                     sample.replace("branch=1 pid", "branch=2 pid"),
                     sample.replace("kind=player tick=720 ", "kind=other tick=720 "),
                     sample.replace("failures=0", "failures=1"),
                     sample.replace("status=unfinished", "status=kill")):
            with self.assertRaises(ValueError):
                parse(text)


if __name__ == "__main__":
    unittest.main()
