"""Reference for the workday rules. Keep this in step with macos/Sources/Engine.

v3.3: countdown only, no clock-in/out. One progress value (counted work
elapsed / quota, lunch removed, clamped to [start, off]) drives both the
countdown and today's earnings, so they start and stop together.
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


def off_time(start, work, lunch_start=LUNCH_START, lunch_end=LUNCH_END):
    """Off time on the same day whose counted work, lunch removed, equals `work`."""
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
    """HH:MM until off time. The last partial minute and anything past it are 00:00."""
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
    def __init__(self, off="18:30", work="8:00", start=None, monthly_cents=0):
        self.off = clock(off)
        self.work = clock(work) if isinstance(work, str) else work
        self.start = clock(start) if isinstance(start, str) else start
        self.monthly_cents = monthly_cents

    @property
    def off_text(self):
        return hm(self.off)

    @property
    def nominal(self):
        if self.start is not None:
            return self.start if self.start < self.off else None
        return nominal_start(self.off, self.work)

    @property
    def valid(self):
        start = self.nominal
        if not (MIN_WORK <= self.work <= MAX_WORK and start is not None and 0 <= start < self.off):
            return False
        return self.start is None or worked(start, self.off) == self.work


def stage(weekday, now, schedule: Schedule, rest_day=False):
    if rest_day or weekday not in WORKDAYS:
        return "weekendSleep"
    start = schedule.nominal
    if start is not None and now < start:
        return "beforeWork"
    if schedule.off <= now < schedule.off + CELEBRATION:
        return "celebrate"
    if now >= schedule.off:
        return "overdue"
    if LUNCH_START <= now < LUNCH_END:
        return "lunch"
    if schedule.off - now < LAST_HOUR:
        return "lastHour"
    return "working"


COPY_KEY = {
    "weekendSleep": "rest_weekend",
    "beforeWork": "before_work",
    "celebrate": "offwork",
    "overdue": "eight_hours_done",
    "lunch": "lunch",
    "lastHour": "last_stage",
    "working": "early",
}


def earned_worked_seconds(now, schedule: Schedule):
    """Counted work from the scheduled start, lunch removed, frozen at off."""
    start = schedule.nominal
    if start is None:
        return 0
    return worked(start, min(now, schedule.off))


def progress(now, schedule: Schedule):
    if schedule.work <= 0:
        return 0.0
    return min(1.0, max(0.0, earned_worked_seconds(now, schedule) / schedule.work))


def present(weekday, now, schedule: Schedule, rest_day=False):
    current = stage(weekday, now, schedule, rest_day)
    phrase = amount(schedule.work)
    if current == "weekendSleep":
        return {
            "stage": current, "hours": "", "off": "", "worked": "",
            "pill": "今天休息" if rest_day else "周末休息",
            "title": "休息日快乐" if rest_day else "周末快乐",
            "copy": COPY_KEY[current], "earned": 0.0, "progress": 0.0,
        }
    done = earned_worked_seconds(now, schedule)
    if current == "beforeWork":
        hours = "未开始"
    elif done >= schedule.work:
        hours = f"已满 {phrase}"
    else:
        end = min(now, schedule.off)
        hours = hms(wall_clock(end, schedule.work - done))
    off = "00:00:00" if now >= schedule.off else hms(schedule.off - now)
    start_text = hm(schedule.nominal or 0)
    pill = {
        "beforeWork": f"{start_text} 上班",
        "celebrate": f"{schedule.off_text} 到点 · 下班啦",
        "overdue": f"{schedule.off_text} 已过 · 金额已停",
        "lunch": "午休中 · 工时暂停",
        "lastHour": f"工作中 · {start_text} 上班",
        "working": f"工作中 · {start_text} 上班",
    }[current]
    earned = earned_amount(done, schedule.work, schedule.monthly_cents)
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
        "earned": earned,
        "earned_line": f"今日已赚 {earned_text(earned)}",
        "progress": progress(now, schedule),
    }
