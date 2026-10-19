import Foundation

/// Today's login reward, as the server sees it.
public struct DailyStatus: Codable, Sendable, Equatable {
    public let day: String
    public let claimedToday: Bool
    /// Days in a row, including today once it's claimed.
    public let streak: Int
    public let todayAmount: Int
    public let cycle: [Int]
    /// Where today sits in the week, 0-based.
    public let cycleIndex: Int
    public let nextResetAt: String

    public init(day: String, claimedToday: Bool, streak: Int, todayAmount: Int, cycle: [Int], cycleIndex: Int, nextResetAt: String) {
        self.day = day
        self.claimedToday = claimedToday
        self.streak = streak
        self.todayAmount = todayAmount
        self.cycle = cycle
        self.cycleIndex = cycleIndex
        self.nextResetAt = nextResetAt
    }

    /// Each day of the week: what it pays and whether it's done, today, or still ahead.
    public enum DayState: Sendable, Equatable { case done, today, ahead }

    public func state(ofDay i: Int) -> DayState {
        if i < cycleIndex { return .done }
        if i == cycleIndex { return claimedToday ? .done : .today }
        return .ahead
    }

    public var resetDate: Date? { ISO8601DateFormatter.withFractions.date(from: nextResetAt) ?? ISO8601DateFormatter().date(from: nextResetAt) }
}

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let withFractions: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

extension APIClient {
    public func dailyStatus() async throws -> DailyStatus {
        try await call("GET", "/v1/rewards/daily", decoding: DailyStatus.self).value
    }

    /// Safe to retry: a second claim the same day gets the same answer and no extra coins.
    public func claimDaily() async throws -> Replayable<DailyStatus> {
        try await call("POST", "/v1/rewards/daily", decoding: DailyStatus.self)
    }
}
