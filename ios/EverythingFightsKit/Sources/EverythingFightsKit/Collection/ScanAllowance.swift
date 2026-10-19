import Foundation

/// Free scans per day, counted on the phone. The server has its own limit on tradable units.
public struct ScanAllowance: Codable, Sendable, Equatable {
    public var day: String = ""
    public var used: Int = 0
    public var perDay: Int = 5

    public init(perDay: Int = 5) { self.perDay = perDay }

    static func dayKey(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public func remaining(on date: Date) -> Int { Self.dayKey(date) == day ? max(perDay - used, 0) : perDay }

    /// Uses one scan if any are left today.
    public mutating func use(on date: Date) -> Bool {
        let key = Self.dayKey(date)
        if key != day { day = key; used = 0 }
        guard used < perDay else { return false }
        used += 1
        return true
    }
}
