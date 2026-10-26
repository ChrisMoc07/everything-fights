import Foundation

/// Weekly seasons, same numbers as the server.
public struct SeasonConfig: Codable, Sendable, Equatable {
    public let epoch: String
    public let days: Int
    public let minFights: Int
    /// Coins by league id.
    public let rewards: [String: Int]

    var epochDate: Date { ISO8601DateFormatter().date(from: epoch) ?? .distantPast }

    /// Season number at a moment. 0 is before the first one.
    public func number(at date: Date) -> Int {
        let t = date.timeIntervalSince(epochDate)
        return t < 0 ? 0 : Int(t / Double(days * 86_400)) + 1
    }

    public func ends(_ number: Int) -> Date {
        epochDate.addingTimeInterval(Double(number * days * 86_400))
    }
}

/// How you did in one season.
public struct SeasonResult: Codable, Sendable, Equatable {
    public let number: Int
    public let startsAt: String
    public let endsAt: String
    public let rating: Int
    public let league: String
    public let fights: Int
    public let reward: Int
    public let eligible: Bool
    public let claimed: Bool

    public var endDate: Date? { ISO8601DateFormatter.withFractions.date(from: endsAt) }

    /// Can you collect it right now?
    public var claimable: Bool { eligible && !claimed && reward > 0 }

    public func markedClaimed() -> SeasonResult {
        SeasonResult(number: number, startsAt: startsAt, endsAt: endsAt, rating: rating, league: league, fights: fights,
                     reward: reward, eligible: eligible, claimed: true)
    }
}

public struct SeasonStatus: Codable, Sendable, Equatable {
    public let current: SeasonResult?
    public let last: SeasonResult?
    public let minFights: Int
    public let rewards: [String: Int]

    /// Fights still needed this season to qualify.
    public var fightsToQualify: Int { max(0, minFights - (current?.fights ?? 0)) }

    public func withLast(_ r: SeasonResult?) -> SeasonStatus {
        SeasonStatus(current: current, last: r, minFights: minFights, rewards: rewards)
    }
}

/// "2d 4h", "5h 12m", "3m". For the season countdown.
public func countdown(from now: Date, to end: Date) -> String {
    let s = max(0, Int(end.timeIntervalSince(now)))
    let d = s / 86_400, h = s % 86_400 / 3600, m = s % 3600 / 60
    if d > 0 { return "\(d)d \(h)h" }
    if h > 0 { return "\(h)h \(m)m" }
    return "\(max(m, s > 0 ? 1 : 0))m"
}

extension APIClient {
    public func season() async throws -> SeasonStatus {
        try await call("GET", "/v1/arena/season", decoding: SeasonStatus.self).value
    }

    /// Last season's coins. Safe to retry.
    public func claimSeason() async throws -> Replayable<SeasonResult> {
        try await call("POST", "/v1/arena/season/claim", decoding: SeasonResult.self)
    }
}
