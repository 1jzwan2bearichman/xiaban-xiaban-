"""Reference for the workday rules. Keep this in step with macos/Sources/Engine.

Expected numbers in the tests come from the v2.2 overview and the v2.3 make-up flow,
not from running this file against itself.
"""

from __future__ import annotations

LUNCH_START = 12 * 3600
LUNCH_END = 13 * 3600
WORKDAYS = {1, 2, 3, 4, 5}
MIN_WORK = 30 * 60
MAX_WORK = 16 * 3600
CELEBRATION = 10
LAST_HOUR = 3600


def overlap(a0, a1, b0, b1):
    lo = max(min(a0, a1), min(b0, b1))
    hi = min(max(a0, a1), max(b0, b1))
    return max(0, hi - lo)


def nominal_start(off, work, lunch_start=LUNCH_START, lunch_end=LUNCH_END):
    if work <= 0 or off <= 0:
        return None
    span = work
    for _ in range(8):
        start = off - span
        if start < 0:
            return None
        needed = work + overlap(start, off, lunch_start, lunch_end)
        if needed == span:
            return start
        span = needed
    start = off - span
    return start if start >= 0 else None


def worked(start, end, lunch_start=LUNCH_START, lunch_end=LUNCH_END):
    if end <= start:
        return 0
    return max(0, (end - start) - overlap(start, end, lunch_start, lunch_end))


def clock_out(start, work, lunch_start=LUNCH_START, lunch_end=LUNCH_END):
    """Clock-out on the same day whose counted work, lunch removed, equals `work`."""
    if work <= 0 or start < 0 or start >= 24 * 3600:
        return None
    off = start + wall_clock(start, work, lunch_start, lunch_end)
    if off <= start or off >= 24 * 3600:
        return None
    if worked(start, off, lunch_start, lunch_end) != work:
        return None
    return off


def wall_clock(now, need, lunch_start=LUNCH_START, lunch_end=LUNCH_END):
    if need <= 0:
        return 0
    span = need
    for _ in range(8):
        needed = need + overlap(now, now + span, lunch_start, lunch_end)
        if needed == span:
            return span
        span = needed
    return span


def hms(seconds):
    seconds = max(0, seconds)
    return f"{seconds // 3600:02d}:{(seconds % 3600) // 60:02d}:{seconds % 60:02d}"


def hm(seconds):
    seconds = max(0, seconds)
    return f"{seconds // 3600:02d}:{(seconds % 3600) // 60:02d}"


def menu_bar_countdown(now, off):
    """HH:MM until clock-out. The last partial minute and anything past it are 00:00."""
    return hm(max(0, off - now))


PAY_DAYS = 21.75


def earned_cents(worked, quota, monthly_cents):
    """Daily pay is monthly/21.75. Today's pay is that times counted work / scheduled day."""
    if monthly_cents <= 0 or quota <= 0 or worked <= 0:
        return 0
    raw = monthly_cents * worked / (PAY_DAYS * quota)
    return int(round(raw))


def yuan_text(cents):
    sign = "-" if cents < 0 else ""
    absolute = abs(cents)
    return f"{sign}{absolute // 100}.{absolute % 100:02d}"


def earned_amount(worked_seconds, quota, monthly_cents):
    if monthly_cents <= 0 or quota <= 0 or worked_seconds <= 0:
        return 0.0
    return monthly_cents / 100 * worked_seconds / (PAY_DAYS * quota)


def earned_text(amount, symbol="¥"):
    return f"{symbol}{max(0.0, amount):.2f}"


def earned_line(worked, quota, monthly_cents, symbol="¥"):
    return f"今日已赚 {earned_text(earned_amount(worked, quota, monthly_cents), symbol)}"


def status_bar_text(style, now, off, worked_seconds, quota, monthly_cents, symbol="¥", resting=None):
    """Menu bar: HH:MM:SS for time, currency symbol + two decimals for money.
    resting is "weekend" or "rest" on days off: words, not numbers, any style."""
    if resting == "rest":
        return "休息"
    if resting == "weekend":
        return "周末"
    if style == "untilOff":
        return hms(max(0, off - now))
    if style == "worked":
        return hms(max(0, worked_seconds))
    return earned_text(earned_amount(worked_seconds, quota, monthly_cents), symbol)


def amount(seconds):
    h, m = divmod(seconds, 3600)
    m //= 60
    if m == 0:
        return f"{h} 小时"
    if m == 30 and h > 0:
        return f"{h}.5 小时"
    if h == 0:
        return f"{m} 分钟"
    return f"{h} 小时 {m} 分"


def clock(text):
    parts = [int(p) for p in text.split(":")]
    if len(parts) == 2:
        h, m = parts
        s = 0
    else:
        h, m, s = parts
    return h * 3600 + m * 60 + s


class Schedule:
    def __init__(self, off="18:30", work="8:00"):
        self.off = clock(off)
        self.work = clock(work) if isinstance(work, str) else work

    @property
    def off_text(self):
        return hm(self.off)

    @property
    def nominal(self):
        return nominal_start(self.off, self.work)

    @property
    def valid(self):
        start = self.nominal
        return (
            MIN_WORK <= self.work <= MAX_WORK
            and start is not None
            and 0 <= start < self.off
        )


def roll(record_day, today, clock_in, clock_out, makeup):
    if record_day == today:
        return clock_in, clock_out, makeup
    return None, None, False


def stage(weekday, now, clock_in, clock_out, makeup, schedule: Schedule, rest_day=False):
    if rest_day or weekday not in WORKDAYS:
        return "weekendSleep"
    clocked_out = clock_in is not None and clock_out is not None
    clocked_in = clock_in is not None and clock_out is None
    if clocked_out:
        return "clockedOut"
    if not clocked_in and now >= schedule.off:
        return "missedDayRest"
    if not clocked_in:
        return "notClockedIn"
    if now >= schedule.off and not makeup and now < schedule.off + CELEBRATION:
        return "celebrate"
    if now >= schedule.off:
        return "overdue"
    done = worked(clock_in, now)
    if done >= schedule.work:
        return "quotaFull"
    if LUNCH_START <= now < LUNCH_END:
        return "lunch"
    need = schedule.work - done
    if wall_clock(now, need) < LAST_HOUR or (schedule.off - now) < LAST_HOUR:
        return "lastHour"
    return "working"


COPY_KEY = {
    "weekendSleep": "clocked_out_weekend",
    "clockedOut": "clocked_out_weekend",
    "missedDayRest": None,
    "notClockedIn": "not_clocked_in",
    "celebrate": "offwork",
    "overdue": "eight_hours_done",
    "quotaFull": "eight_hours_done",
    "lunch": None,
    "lastHour": "last_stage",
    "working": "early",
}


def present(weekday, now, clock_in, clock_out, makeup, schedule: Schedule, rest_day=False, overtime=False):
    current = stage(weekday, now, clock_in, clock_out, makeup, schedule, rest_day)
    phrase = amount(schedule.work)
    if current == "weekendSleep":
        return {
            "stage": current,
            "hours": "",
            "off": "",
            "worked": "",
            "pill": "今天休息 · 不用打卡" if rest_day else "周末 · 不用打卡",
            "title": "休息日快乐" if rest_day else "周末快乐",
            "copy": COPY_KEY[current],
        }
    if clock_in is None:
        done = 0
        hours = "未开始"
    else:
        end = clock_out if clock_out is not None else now
        if not overtime:
            end = min(end, schedule.off)
        done = worked(clock_in, end)
        if done >= schedule.work:
            hours = f"已满 {phrase}"
        else:
            hours = hms(wall_clock(end, schedule.work - done))
    if now >= schedule.off:
        if current == "celebrate" or (current == "overdue" and not makeup):
            off = "00:00:00"
        else:
            off = "已到点"
    else:
        off = hms(schedule.off - now)
    pill = {
        "clockedOut": f"已打下班卡 {hm(clock_out or 0)}",
        "missedDayRest": f"未打卡 · 已过 {schedule.off_text}",
        "notClockedIn": "未打卡",
        "celebrate": f"{schedule.off_text} 到点 · 未打下班卡",
        "overdue": "加班中 · 金额继续累计" if overtime else f"{schedule.off_text} 已过 · 金额已停",
        "quotaFull": f"已满 {phrase} · 未打下班卡",
        "lunch": "午休中 · 工时暂停",
        "lastHour": f"工作中 · {hm(clock_in or 0)} 上班",
        "working": f"工作中 · {hm(clock_in or 0)} 上班",
    }[current]
    return {
        "stage": current,
        "hours": hours,
        "off": off,
        "worked": f"今日已上 {hm(done)}",
        "pill": pill,
        "title": None,
        "copy": COPY_KEY[current],
        "hours_label": f"距满 {phrase}",
        "off_label": f"距 {schedule.off_text} 下班",
    }


def tap(weekday, now, clock_in, clock_out, makeup, schedule: Schedule, rest_day=False):
    current = stage(weekday, now, clock_in, clock_out, makeup, schedule, rest_day)
    if current == "notClockedIn":
        return now, None, False, "clockIn"
    if current == "missedDayRest":
        return schedule.nominal, None, True, "makeup"
    if current in {"working", "lunch", "lastHour", "quotaFull", "celebrate", "overdue"}:
        return clock_in, now, makeup, "clockOut"
    if current == "clockedOut":
        return clock_in, clock_out, makeup, "pokeRelax"
    return clock_in, clock_out, makeup, "pokeSleep"
