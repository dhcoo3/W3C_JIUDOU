"""Synthetic records only. No actual player data."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

if __package__:
    from .summarize_blind import summarize, collect
else:
    from summarize_blind import summarize, collect


def fixture():
    lines = ["BLIND BEGIN v=1 seed=10 block=2 x=-1 y=2", "EVENT 0.00 MAP ,thunder0,ice0,0="]
    for t in [1, *range(15, 361, 15)]:
        lines.append(f"EVENT {t}.00 STATE 7 6600 -1 2 11/0/0/0/0/0")
        for k, e in [(30, "PING 1 thunder region"), (90, "GUARDIAN 1"), (120, "CAPTURE 1 thunder"),
                     (180, "BOSS 1"), (195, "KILL 1"), (210, "DEATH 1"), (225, "REVIVE "),
                     (300, "BRANCH 2")]:
            if t == k:
                lines.append(f"EVENT {k}.00 {e}")
    return "\n".join(lines + ["BLIND END 360.00 six_minutes"])


class StudyTest(unittest.TestCase):
    def test_boundary(self):
        r = summarize(fixture())
        self.assertEqual(r["status"], "满六分钟")
        self.assertTrue(r["ping_30s"] and r["capture_90_120s"] and r["capture_by_180s"])
        self.assertEqual((r["wolf_kill"], r["branch"]["detail"], r["deaths"]), (195, "2", [210]))
        self.assertEqual(r["final_state"]["slots"], "11/0/0/0/0/0")

    def test_incomplete(self):
        sample = fixture().split("EVENT 30.00")[0]
        self.assertEqual(summarize(sample)["status"], "截断")
        r = summarize(sample + "BLIND END 16.50 全队阵亡，挑战失败")
        self.assertEqual(r["status"], "提前结算")
        self.assertIsNone(r["first_capture"])
        self.assertIsNone(r["final_state"])
        self.assertEqual(summarize(fixture().replace("EVENT 15.00 STATE 7 6600 -1 2 11/0/0/0/0/0\n", ""))["missing"], [15])

    def test_invalid(self):
        for log in ["PROBE " + fixture(), "BLIND INVALID expected solo PVE 1 H0N0",
                    fixture().replace("30.00 PING", "29.75 PING"), fixture() + "\n" + fixture(),
                    fixture().replace("11/0/0/0/0/0", "11/0"), fixture().replace("360.00 six", "300.00 six")]:
            with self.assertRaises(ValueError):
                summarize(log)

    def test_duplicate(self):
        with TemporaryDirectory() as temp:
            path = Path(temp) / "1.log"
            path.write_text(fixture(), encoding="utf-8")
            with self.assertRaises(ValueError):
                collect([path, path])


if __name__ == "__main__":
    unittest.main()
