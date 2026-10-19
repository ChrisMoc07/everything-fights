import Foundation

/// "2026-10-17" in UTC, so the day flips at the same moment for everyone.
public func utcDayKey(_ date: Date) -> String { ScanAllowance.dayKey(date) }

func utcDayNumber(_ date: Date) -> Int {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    return cal.ordinality(of: .day, in: .era, for: date) ?? 0
}
