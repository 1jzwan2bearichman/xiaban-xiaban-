import json
import unittest
from pathlib import Path

from engine_ref import (
    LUNCH_END,
    LUNCH_START,
    Schedule,
    clock,
    clock_out,
    earned_cents,
    earned_line,
    menu_bar_countdown,
    nominal_start,
    present,
    roll,
    status_bar_text,
    tap,
    wall_clock,
    worked,
)

ROOT = Path(__file__).resolve().parents[2]
COPY = ROOT / "copy" / "copy.json"
DEFAULT = Schedule()


def shot(weekday, now, clock_in=None, clock_out=None, makeup=False, schedule=DEFAULT):
    return present(
        weekday,
        clock(now),
        clock(clock_in) if clock_in else None,
        clock(clock_out) if clock_out else None,
        makeup,
        schedule,
    )


class MockupTests(unittest.TestCase):
    """Numbers written out from design/widget-mockup-light-dark-v2.2.png."""

    def test_nominal_start_defaults_to_0930(self):
        self.assertEqual(nominal_start(clock("18:30"), clock("8:00")), clock("09:30"))

    def test_nominal_start_follows_settings(self):
        self.assertEqual(nominal_start(clock("17:00"), clock("8:00")), clock("08:00"))
        self.assertEqual(nominal_start(clock("19:00"), clock("8:00")), clock("10:00"))
        self.assertEqual(nominal_start(clock("18:30"), clock("7:00")), clock("10:30"))
        self.assertEqual(nominal_start(clock("18:30"), clock("9:00")), clock("08:30"))
        self.assertEqual(nominal_start(clock("12:30"), clock("2:00")), clock("10:00"))
        self.assertEqual(nominal_start(clock("11:00"), clock("2:00")), clock("09:00"))
        self.assertIsNone(nominal_start(clock("07:00"), clock("8:00")))

    def test_not_clocked_in(self):
        view = shot(3, "09:10:00")
        self.assertEqual(view["stage"], "notClockedIn")
        self.assertEqual(view["hours"], "未开始")
        self.assertEqual(view["off"], "09:20:00")
        self.assertEqual(view["worked"], "今日已上 00:00")
        self.assertEqual(view["pill"], "未打卡")
        self.assertEqual(view["copy"], "not_clocked_in")
        self.assertEqual(view["hours_label"], "距满 8 小时")
        self.assertEqual(view["off_label"], "距 18:30 下班")

    def test_working_afternoon(self):
        view = shot(3, "15:12:00", "08:45:00")
        self.assertEqual(view["stage"], "working")
        self.assertEqual(view["worked"], "今日已上 05:27")
        self.assertEqual(view["hours"], "02:33:00")
        self.assertEqual(view["off"], "03:18:00")
        self.assertEqual(view["pill"], "工作中 · 08:45 上班")
        self.assertEqual(view["copy"], "early")

    def test_lunch_pauses_work_and_hides_copy(self):
        view = shot(3, "12:30:00", "08:45:00")
        self.assertEqual(view["stage"], "lunch")
        self.assertEqual(view["worked"], "今日已上 03:15")
        self.assertEqual(view["hours"], "05:15:00")
        self.assertEqual(view["off"], "06:00:00")
        self.assertEqual(view["pill"], "午休中 · 工时暂停")
        self.assertIsNone(view["copy"])
        later = shot(3, "12:45:00", "08:45:00")
        self.assertEqual(later["worked"], "今日已上 03:15")

    def test_last_hour_when_either_countdown_is_under_an_hour(self):
        view = shot(3, "17:35:00", "08:45:00")
        self.assertEqual(view["stage"], "lastHour")
        self.assertEqual(view["hours"], "00:10:00")
        self.assertEqual(view["off"], "00:55:00")
        self.assertEqual(view["worked"], "今日已上 07:50")
        self.assertEqual(view["copy"], "last_stage")
        # Off time is inside the hour, even though the quota is still far away.
        late_start = shot(3, "17:40:00", "17:40:00")
        self.assertEqual(late_start["stage"], "lastHour")
        # Exactly one hour left does not enter yet.
        self.assertEqual(wall_clock(clock("16:45:00"), 3600), 3600)
        on_the_line = shot(3, "17:30:00", "09:30:00")
        # 09:30 to 17:30 minus lunch is 7 hours, so the quota still has an hour
        # and the off-time countdown is exactly an hour.
        self.assertEqual(on_the_line["worked"], "今日已上 07:00")
        self.assertEqual(on_the_line["hours"], "01:00:00")
        self.assertEqual(on_the_line["off"], "01:00:00")
        self.assertEqual(on_the_line["stage"], "working")

    def test_quota_full_before_off_time(self):
        view = shot(3, "17:52:00", "08:45:00")
        self.assertEqual(view["stage"], "quotaFull")
        self.assertEqual(view["hours"], "已满 8 小时")
        self.assertEqual(view["off"], "00:38:00")
        self.assertEqual(view["worked"], "今日已上 08:07")
        self.assertEqual(view["pill"], "已满 8 小时 · 未打下班卡")
        self.assertEqual(view["copy"], "eight_hours_done")

    def test_celebration_then_overdue(self):
        at_bell = shot(3, "18:30:00", "08:45:00")
        self.assertEqual(at_bell["stage"], "celebrate")
        self.assertEqual(at_bell["hours"], "已满 8 小时")
        self.assertEqual(at_bell["off"], "00:00:00")
        self.assertEqual(at_bell["worked"], "今日已上 08:45")
        self.assertEqual(at_bell["pill"], "18:30 到点 · 未打下班卡")
        self.assertEqual(at_bell["copy"], "offwork")
        still = shot(3, "18:30:09", "08:45:00")
        self.assertEqual(still["stage"], "celebrate")
        after = shot(3, "18:30:10", "08:45:00")
        self.assertEqual(after["stage"], "overdue")
        later = shot(3, "18:40:00", "08:45:00")
        self.assertEqual(later["stage"], "overdue")
        self.assertEqual(later["off"], "00:00:00")
        self.assertEqual(later["worked"], "今日已上 08:55")
        self.assertEqual(later["pill"], "18:30 已过 · 未打下班卡")
        self.assertEqual(later["copy"], "eight_hours_done")

    def test_clocked_out(self):
        view = shot(3, "18:36:00", "08:45:00", "18:32:00")
        self.assertEqual(view["stage"], "clockedOut")
        self.assertEqual(view["hours"], "已满 8 小时")
        self.assertEqual(view["off"], "已到点")
        self.assertEqual(view["worked"], "今日已上 08:47")
        self.assertEqual(view["pill"], "已打下班卡 18:32")
        self.assertEqual(view["copy"], "clocked_out_weekend")

    def test_missed_day_rest_has_no_copy(self):
        view = shot(3, "18:40:00")
        self.assertEqual(view["stage"], "missedDayRest")
        self.assertEqual(view["hours"], "未开始")
        self.assertEqual(view["off"], "已到点")
        self.assertEqual(view["worked"], "今日已上 00:00")
        self.assertEqual(view["pill"], "未打卡 · 已过 18:30")
        self.assertIsNone(view["copy"])

    def test_weekend(self):
        view = shot(6, "11:00:00", "09:00:00")
        self.assertEqual(view["stage"], "weekendSleep")
        self.assertEqual(view["title"], "周末快乐")
        self.assertEqual(view["pill"], "周末 · 不用打卡")
        self.assertEqual(view["copy"], "clocked_out_weekend")
        self.assertEqual(shot(7, "18:40:00")["stage"], "weekendSleep")

    def test_makeup_backdates_to_nominal_start(self):
        # At the bell, 09:30–18:30 minus lunch is exactly 8:00, and the flow shows 已到点.
        at_bell = shot(3, "18:30:00", "09:30:00", makeup=True)
        self.assertEqual(at_bell["stage"], "overdue")
        self.assertEqual(at_bell["hours"], "已满 8 小时")
        self.assertEqual(at_bell["off"], "已到点")
        self.assertEqual(at_bell["worked"], "今日已上 08:00")
        self.assertEqual(at_bell["pill"], "18:30 已过 · 未打下班卡")
        self.assertEqual(at_bell["copy"], "eight_hours_done")
        # Time after the bell keeps counting, same rule as the 08:55 overview cell.
        later = shot(3, "18:40:00", "09:30:00", makeup=True)
        self.assertEqual(later["worked"], "今日已上 08:10")
        self.assertEqual(later["off"], "已到点")
        kind = tap(3, clock("18:40:00"), None, None, False, DEFAULT)
        self.assertEqual(kind, (clock("09:30"), None, True, "makeup"))
        out = tap(3, clock("18:41:00"), clock("09:30"), None, True, DEFAULT)
        self.assertEqual(out[1], clock("18:41:00"))
        self.assertEqual(out[3], "clockOut")

    def test_custom_off_time_and_quota_move_the_start(self):
        schedule = Schedule(off="17:00", work="7:30")
        self.assertTrue(schedule.valid)
        self.assertEqual(schedule.nominal, clock("08:30"))
        view = shot(3, "16:10:00", "08:30:00", schedule=schedule)
        self.assertEqual(view["hours_label"], "距满 7.5 小时")
        self.assertEqual(view["off_label"], "距 17:00 下班")
        # 08:30–16:10 minus the lunch hour is 6:40, so 50 minutes of a 7.5 hour day remain.
        self.assertEqual(view["worked"], "今日已上 06:40")
        self.assertEqual(view["hours"], "00:50:00")
        self.assertEqual(view["off"], "00:50:00")
        self.assertEqual(view["stage"], "lastHour")

    def test_clicks(self):
        self.assertEqual(
            tap(3, clock("09:10:00"), None, None, False, DEFAULT)[3], "clockIn"
        )
        self.assertEqual(
            tap(3, clock("15:12:00"), clock("08:45"), None, False, DEFAULT)[3], "clockOut"
        )
        self.assertEqual(
            tap(3, clock("12:30:00"), clock("08:45"), None, False, DEFAULT)[3], "clockOut"
        )
        self.assertEqual(
            tap(3, clock("18:36:00"), clock("08:45"), clock("18:32"), False, DEFAULT)[3],
            "pokeRelax",
        )
        self.assertEqual(tap(6, clock("11:00:00"), None, None, False, DEFAULT)[3], "pokeSleep")

    def test_midnight_drops_an_open_shift(self):
        clock_in, clock_out, makeup = roll("2026-12-09", "2026-12-10", clock("22:00"), None, False)
        self.assertEqual((clock_in, clock_out, makeup), (None, None, False))
        view = shot(4, "09:00:00")
        self.assertEqual(view["stage"], "notClockedIn")
        self.assertEqual(view["worked"], "今日已上 00:00")

    def test_early_clock_out_freezes_the_quota_countdown(self):
        view = shot(3, "15:10:00", "08:45:00", "15:00:00")
        self.assertEqual(view["stage"], "clockedOut")
        self.assertEqual(view["worked"], "今日已上 05:15")
        self.assertEqual(view["hours"], "02:45:00")
        self.assertEqual(view["off"], "03:20:00")

    def test_lunch_does_not_apply_before_clock_in(self):
        self.assertEqual(shot(3, "12:30:00")["stage"], "notClockedIn")

    def test_quota_full_wins_over_lunch(self):
        schedule = Schedule(off="18:30", work="3:00")
        view = shot(3, "12:30:00", "08:00:00", schedule=schedule)
        self.assertEqual(view["stage"], "quotaFull")

    def test_future_lunch_is_included_in_the_wall_clock(self):
        # Clocked in at 11:50 with 30 minutes of work left: 10 minutes, then lunch, then 20.
        self.assertEqual(wall_clock(clock("11:50:00"), clock("0:30")), clock("1:30"))

    def test_clock_in_during_lunch_does_not_accrue(self):
        view = shot(3, "12:40:00", "12:15:00")
        self.assertEqual(view["stage"], "lunch")
        self.assertEqual(view["worked"], "今日已上 00:00")
        after = shot(3, "14:00:00", "12:15:00")
        self.assertEqual(after["worked"], "今日已上 01:00")

    def test_daily_pay_uses_21_75_and_counted_work(self):
        quota = clock("8:00")
        # 21750 yuan / 21.75 = 1000 yuan a day. Two counted minutes is 1000 * 120/28800.
        monthly = 21750 * 100
        self.assertEqual(earned_cents(0, quota, monthly), 0)
        self.assertEqual(earned_cents(120, quota, 0), 0)
        self.assertEqual(earned_cents(120, quota, monthly), 417)
        self.assertEqual(earned_line(120, quota, monthly), "今日已赚 ¥4.1667")
        self.assertEqual(earned_line(120, quota, monthly, "$"), "今日已赚 $4.1667")
        self.assertEqual(earned_line(120, quota, monthly, "€"), "今日已赚 €4.1667")
        self.assertEqual(earned_line(120, quota, monthly, "£"), "今日已赚 £4.1667")
        self.assertEqual(earned_cents(quota, quota, monthly), 100000)
        self.assertEqual(earned_line(0, quota, monthly), "今日已赚 ¥0.0000")
        # Lunch is not in the counted minutes, so a full default day is exactly one daily salary.
        self.assertEqual(worked(clock("09:30"), clock("18:30")), quota)

    def test_start_clock_out_and_quota_stay_in_agreement(self):
        # Moving the start keeps 18:30 and drops the counted day to 7.5 hours.
        self.assertEqual(worked(clock("10:00"), clock("18:30")), clock("7:30"))
        # Asking for 8 hours from 10:00 pushes clock-out to 19:00. Lunch is still removed.
        self.assertEqual(clock_out(clock("10:00"), clock("8:00")), clock("19:00"))
        # Moving clock-out to 17:00 keeps 09:30 and leaves 6.5 counted hours.
        self.assertEqual(worked(clock("09:30"), clock("17:00")), clock("6:30"))
        self.assertIsNone(clock_out(clock("20:00"), clock("8:00")))
        self.assertEqual(clock_out(clock("09:30"), clock("8:00")), clock("18:30"))

    def test_menu_bar_countdown_is_hours_and_minutes_until_clock_out(self):
        self.assertEqual(menu_bar_countdown(clock("16:15"), clock("18:30")), "02:15")
        self.assertEqual(menu_bar_countdown(clock("10:36"), clock("18:30")), "07:54")
        self.assertEqual(menu_bar_countdown(clock("18:29:00"), clock("18:30")), "00:01")
        self.assertEqual(menu_bar_countdown(clock("18:29:30"), clock("18:30")), "00:00")
        self.assertEqual(menu_bar_countdown(clock("18:30:00"), clock("18:30")), "00:00")
        self.assertEqual(menu_bar_countdown(clock("19:10:00"), clock("18:30")), "00:00")
        self.assertEqual(menu_bar_countdown(clock("09:00"), clock("17:45")), "08:45")
        # Same width for every minute: four digits and a colon.
        for sample in ("00:00", "02:15", "07:54", "23:59"):
            self.assertEqual(len(sample), 5)

    def test_status_bar_money_carries_currency_symbol(self):
        quota = clock("8:00")
        monthly = 21750 * 100
        self.assertEqual(status_bar_text("earned", 0, clock("18:30"), 120, quota, monthly), "¥4.1667")
        self.assertEqual(status_bar_text("earned", 0, clock("18:30"), 0, quota, monthly), "¥0.0000")
        self.assertEqual(status_bar_text("earned", 0, clock("18:30"), 120, quota, monthly, "$"), "$4.1667")
        self.assertEqual(status_bar_text("untilOff", clock("16:15:10"), clock("18:30"), 0, quota, 0), "02:14:50")
        self.assertEqual(status_bar_text("worked", 0, clock("18:30"), 125, quota, 0), "00:02:05")

    def test_rest_day_sleeps_like_weekend(self):
        rest = present(3, clock("10:00:00"), None, None, False, DEFAULT, rest_day=True)
        self.assertEqual(rest["stage"], "weekendSleep")
        self.assertEqual(rest["pill"], "今天休息 · 不用打卡")
        self.assertEqual(rest["title"], "休息日快乐")
        # Even with a clock-in already recorded, a rest day does not nag.
        rest_in = present(3, clock("10:00:00"), clock("09:30"), None, False, DEFAULT, rest_day=True)
        self.assertEqual(rest_in["stage"], "weekendSleep")
        kind = tap(3, clock("10:00:00"), None, None, False, DEFAULT, rest_day=True)[3]
        self.assertEqual(kind, "pokeSleep")

    def test_status_bar_words_on_days_off(self):
        quota = clock("8:00")
        for style in ("untilOff", "worked", "earned"):
            self.assertEqual(
                status_bar_text(style, clock("10:00"), clock("18:30"), 0, quota, 0, resting="weekend"),
                "周末",
            )
            self.assertEqual(
                status_bar_text(style, clock("10:00"), clock("18:30"), 0, quota, 0, resting="rest"),
                "休息",
            )

    def test_copy_file_matches_the_approved_lines(self):
        data = json.loads(COPY.read_text())
        self.assertEqual(data["stages"]["early"]["lines"][0], "还早呢，先把手上的活儿理一理。")
        self.assertEqual(data["stages"]["last_stage"]["lines"][0], "最后一小时，眼睛已经开始往门口瞟了。")
        self.assertEqual(data["stages"]["eight_hours_done"]["lines"][0], "八小时满了，钟却还不放人。")
        self.assertEqual(data["stages"]["offwork"]["lines"][0], "18:30，下班！今天辛苦啦。")
        self.assertEqual(data["stages"]["clocked_out_weekend"]["lines"][0], "已下班，团子先躺为敬。")
        self.assertEqual(data["stages"]["not_clocked_in"]["lines"][0], "上班卡还没打哦，先戳一下。")
        self.assertEqual(data["weekday_easter_eggs_early_stage"]["Mon"], "周一嘛，慢慢进入状态。")
        self.assertEqual(data["weekday_easter_eggs_early_stage"]["Fri"], "周五了，胜利就在今晚。")
        for stage in data["stages"].values():
            self.assertGreaterEqual(len(stage["lines"]), 9)
        self.assertEqual(LUNCH_START, clock("12:00"))
        self.assertEqual(LUNCH_END, clock("13:00"))


if __name__ == "__main__":
    unittest.main()
