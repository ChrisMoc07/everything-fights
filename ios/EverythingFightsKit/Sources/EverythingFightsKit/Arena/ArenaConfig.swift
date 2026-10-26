import Foundation

public struct League: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let min: Int
    public let color: String
}

public struct ArenaConfig: Codable, Sendable, Equatable {
    public let startRating: Int
    public let kFactor: Int
    public let minRating: Int
    public let fightsPerDay: Int
    public let leagues: [League]
    public let season: SeasonConfig?

    public func league(for rating: Int) -> League {
        leagues.last { rating >= $0.min } ?? leagues[0]
    }

    /// The next league up and how far away it is, nil at the top.
    public func nextLeague(after rating: Int) -> (league: League, needed: Int)? {
        guard let next = leagues.first(where: { $0.min > rating }) else { return nil }
        return (next, next.min - rating)
    }

    /// Progress through the current league, 0...1 (1 in the top league).
    public func leagueProgress(_ rating: Int) -> Double {
        let cur = league(for: rating)
        guard let next = nextLeague(after: rating) else { return 1 }
        return Double(rating - cur.min) / Double(next.league.min - cur.min)
    }
}

/// Same Elo math as the server (server/src/service/arena.ts).
public enum Elo {
    public static func expected(_ me: Int, vs other: Int) -> Double { 1 / (1 + pow(10, Double(other - me) / 400)) }

    public static func delta(_ me: Int, vs other: Int, score: Double, k: Int) -> Int {
        Int((Double(k) * (score - expected(me, vs: other))).rounded())
    }
}
