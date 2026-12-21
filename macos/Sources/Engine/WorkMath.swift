import Foundation

enum WorkMath {
    static func overlap(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int) -> Int {
        let lo = max(min(a0, a1), min(b0, b1))
        let hi = min(max(a0, a1), max(b0, b1))
        return max(0, hi - lo)
    }

    /// Walk backward from clock-out until the worked time, excluding lunch, equals `work`.
    /// One lunch interval settles in a few steps. Returns nil if the start is before midnight.
    static func nominalStart(off: Int, work: Int, lunchStart: Int, lunchEnd: Int) -> Int? {
        guard work > 0, off > 0 else { return nil }
        var span = work
        for _ in 0..<8 {
            let start = off - span
            if start < 0 { return nil }
            let needed = work + overlap(start, off, lunchStart, lunchEnd)
            if needed == span { return start }
            span = needed
        }
        let start = off - span
        return start >= 0 ? start : nil
    }

    static func worked(from start: Int, to end: Int, lunchStart: Int, lunchEnd: Int) -> Int {
        guard end > start else { return 0 }
        return max(0, (end - start) - overlap(start, end, lunchStart, lunchEnd))
    }

    /// Fractional variant so earnings can tick smoothly between whole seconds.
    static func worked(from start: Double, to end: Double, lunchStart: Int, lunchEnd: Int) -> Double {
        guard end > start else { return 0 }
        let lo = max(start, Double(lunchStart))
        let hi = min(end, Double(lunchEnd))
        return max(0, (end - start) - max(0, hi - lo))
    }

    /// Clock-out that makes counted work, excluding lunch, equal `work`. Nil if it is not the same day.
    static func clockOut(start: Int, work: Int, lunchStart: Int, lunchEnd: Int) -> Int? {
        guard work > 0, start >= 0, start < 24 * 3600 else { return nil }
        let span = wallClock(now: start, need: work, lunchStart: lunchStart, lunchEnd: lunchEnd)
        let off = start + span
        guard off > start, off < 24 * 3600 else { return nil }
        guard worked(from: start, to: off, lunchStart: lunchStart, lunchEnd: lunchEnd) == work else { return nil }
        return off
    }

    /// Wall-clock seconds until `need` more work seconds accrue. Lunch still ahead is waited out.
    static func wallClock(now: Int, need: Int, lunchStart: Int, lunchEnd: Int) -> Int {
        if need <= 0 { return 0 }
        var span = need
        for _ in 0..<8 {
            let needed = need + overlap(now, now + span, lunchStart, lunchEnd)
            if needed == span { return span }
            span = needed
        }
        return span
    }
}
