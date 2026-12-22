import json
import unittest
from pathlib import Path

from engine_ref import (
    LUNCH_END,
    LUNCH_START,
    Schedule,
    clock,
    earned_amount,
    earned_cents,
    earned_line,
    earned_worked_seconds,
    menu_bar_countdown,
    nominal_start,
    off_time,
    present,
    progress,
    status_bar_text,
    wall_clock,
    worked,
)

ROOT = Path(__file__).resolve().parents[2]
COPY = ROOT / "copy" / "copy.json"
# Default day 09:30-18:30, 8h quota, monthly salary 8000.00 -> daily 8000/21.75
DEFAULT = Schedule(monthly_cents=800000)
DAILY = 8000 / 21.75


def shot(weekday, now, schedule=DEFAULT, rest_day=False):
    return present(weekday, clock(now), schedule, rest_day=rest_day)


class ScheduleTests(unittest.TestCase):
    def test_nominal_start(self):
        self.assertEqual(nominal_start(clock("18:30"), clock("8:00")), clock("09:30"))
        self.assertEqual(nominal_start(clock("17:00"), clock("8:00")), clock("08:00"))
        self.assertEqual(nominal_start(clock("19:00"), clock("8:00")), clock("10:00"))
        self.assertEqual(nominal_start(clock("18:30"), clock("7:00")), clock("10:30"))
        self.assertIsNone(nominal_start(clock("07:00"), clock("8:00")))

    def test_start_off_quota_agree(self):
        self.assertEqual(worked(clock("09:30"), clock("18:30")), clock("8:00"))
        self.assertEqual(off_time(clock("09:30"), clock("8:00")), clock("18:30"))
        self.assertEqual(off_time(clock("10:00"), clock("8:00")), clock("19:00"))
        self.assertIsNone(off_time(clock("20:00"), clock("8:00")))
        self.assertTrue(Schedule(start="09:30").valid)
        self.assertFalse(Schedule(start="10:00").valid)  # quota would be 7.5h


class BoundaryTests(unittest.TestCase):
    """Countdown and earnings share one progress: same start, same stop."""

    def test_0929_before_work(self):
        v = shot(3, "09:29:00")
        self.assertEqual(v["stage"], "beforeWork")
        self.assertEqual(v["hours"], "未开始")
        self.assertEqual(v["off"], "09:01:00")
        self.assertEqual(v["worked"], "今日已上 00:00")
        self.assertEqual(v["earned"], 0.0)
        self.assertEqual(v["progress"], 0.0)
        self.assertEqual(v["pill"], "09:30 上班")
        self.assertEqual(v["copy"], "before_work")

    def test_0930_start_together(self):
        v = shot(3, "09:30:00")
        self.assertEqual(v["stage"], "working")
        self.assertEqual(v["off"], "09:00:00")
        self.assertEqual(v["earned"], 0.0)
        later = shot(3, "10:30:00")
        self.assertEqual(later["worked"], "今日已上 01:00")
        self.assertAlmostEqual(later["earned"], DAILY / 8)
        self.assertAlmostEqual(later["progress"], 0.125)

    def test_1200_lunch_pauses_earnings_countdown_continues(self):
        noon = shot(3, "12:00:00")
        self.assertEqual(noon["stage"], "lunch")
        self.assertEqual(noon["worked"], "今日已上 02:30")
        self.assertEqual(noon["off"], "06:30:00")
        half = shot(3, "12:30:00")
        self.assertEqual(half["earned"], noon["earned"])  # money paused
        self.assertEqual(half["off"], "06:00:00")          # countdown moved
        self.assertEqual(half["copy"], "lunch")

    def test_1300_resumes(self):
        v = shot(3, "13:00:00")
        self.assertEqual(v["stage"], "working")
        self.assertEqual(v["worked"], "今日已上 02:30")
        self.assertEqual(v["off"], "05:30:00")
        self.assertAlmostEqual(v["earned"], DAILY * 2.5 / 8)

    def test_1830_stop_together_at_daily_pay(self):
        v = shot(3, "18:30:00")
        self.assertEqual(v["stage"], "celebrate")
        self.assertEqual(v["off"], "00:00:00")
        self.assertEqual(v["hours"], "已满 8 小时")
        self.assertEqual(v["worked"], "今日已上 08:00")
        self.assertAlmostEqual(v["earned"], DAILY)
        self.assertEqual(v["progress"], 1.0)

    def test_1831_and_2000_frozen(self):
        at_off = shot(3, "18:30:00")
        for t in ("18:31:00", "20:00:00", "23:59:00"):
            v = shot(3, t)
            self.assertEqual(v["stage"], "overdue")
            self.assertEqual(v["off"], "00:00:00")
            self.assertEqual(v["earned"], at_off["earned"])
            self.assertEqual(v["worked"], "今日已上 08:00")
            self.assertEqual(v["pill"], "18:30 已过 · 金额已停")

    def test_progress_is_the_single_source(self):
        for t in ("09:29:00", "09:30:00", "12:00:00", "13:00:00",
                  "18:30:00", "18:31:00", "20:00:00"):
            now = clock(t)
            self.assertAlmostEqual(
                earned_amount(earned_worked_seconds(now, DEFAULT), DEFAULT.work, 800000),
                DAILY * progress(now, DEFAULT),
            )


class StageTests(unittest.TestCase):
    def test_last_hour(self):
        v = shot(3, "17:35:00")
        self.assertEqual(v["stage"], "lastHour")
        self.assertEqual(v["off"], "00:55:00")
        self.assertEqual(v["worked"], "今日已上 07:05")
        self.assertEqual(shot(3, "17:30:00")["stage"], "working")  # exactly 1h left

    def test_weekend_and_rest(self):
        sat = shot(6, "10:00:00")
        self.assertEqual(sat["stage"], "weekendSleep")
        self.assertEqual(sat["title"], "周末快乐")
        self.assertEqual(sat["copy"], "rest_weekend")
        rest = shot(3, "10:00:00", rest_day=True)
        self.assertEqual(rest["title"], "休息日快乐")
        self.assertEqual(rest["pill"], "今天休息")

    def test_wall_clock_waits_out_lunch(self):
        self.assertEqual(wall_clock(clock("11:50:00"), clock("0:30")), clock("1:30"))
        self.assertEqual(wall_clock(clock("16:45:00"), 3600), 3600)


class MoneyTests(unittest.TestCase):
    def test_earned(self):
        quota = clock("8:00")
        self.assertEqual(earned_cents(quota, quota, 800000), round(800000 / 21.75))
        self.assertEqual(earned_cents(0, quota, 800000), 0)
        self.assertEqual(earned_cents(quota, quota, 0), 0)
        self.assertEqual(earned_line(120, quota, 800000), "今日已赚 ¥1.53")

    def test_menu_bar(self):
        quota = clock("8:00")
        self.assertEqual(menu_bar_countdown(clock("16:15"), clock("18:30")), "02:15")
        self.assertEqual(menu_bar_countdown(clock("18:30"), clock("18:30")), "00:00")
        self.assertEqual(menu_bar_countdown(clock("20:00"), clock("18:30")), "00:00")
        self.assertEqual(status_bar_text("untilOff", clock("16:15:10"), clock("18:30"), 0, quota, 0), "02:14:50")
        self.assertEqual(status_bar_text("untilOff", clock("20:00"), clock("18:30"), 0, quota, 0), "00:00:00")
        self.assertEqual(status_bar_text("worked", 0, clock("18:30"), quota, quota, 0), "08:00:00")
        self.assertEqual(status_bar_text("earned", 0, clock("18:30"), quota, quota, 800000), "¥367.82")
        self.assertEqual(status_bar_text("earned", 0, clock("18:30"), 0, quota, 800000), "¥0.00")
        for style in ("untilOff", "worked", "earned"):
            self.assertEqual(status_bar_text(style, clock("10:00"), clock("18:30"), 0, quota, 0, resting="weekend"), "周末")
            self.assertEqual(status_bar_text(style, clock("10:00"), clock("18:30"), 0, quota, 0, resting="rest"), "休息")


class CopyTests(unittest.TestCase):
    def test_copy_keys_match_stages_no_clocking(self):
        data = json.loads(COPY.read_text(encoding="utf-8"))
        self.assertEqual(
            set(data["stages"]),
            {"early", "last_stage", "eight_hours_done", "offwork",
             "rest_weekend", "before_work", "lunch"},
        )
        blob = json.dumps(data, ensure_ascii=False)
        self.assertNotIn("打卡", blob)
        self.assertEqual(data["stages"]["rest_weekend"]["lines"][0], "已下班，先躺为敬。")
        self.assertEqual(LUNCH_START, clock("12:00"))
        self.assertEqual(LUNCH_END, clock("13:00"))


if __name__ == "__main__":
    unittest.main()
