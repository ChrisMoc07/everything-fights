import Foundation

/// The leagues laid out as a road, bottom to top, with where you are on it.
public struct LeagueRoad: Sendable, Equatable {
    public struct Stop: Sendable, Equatable, Identifiable {
        public let league: League
        /// Coins this league pays at the end of a season.
        public let seasonReward: Int
        public let reached: Bool
        public let isCurrent: Bool
        /// 0...1 through this league toward the next (1 once passed).
        public let progress: Double

        public var id: String { league.id }
    }

    public let stops: [Stop]

    public init(config: ArenaConfig, rating: Int) {
        let current = config.league(for: rating)
        stops = config.leagues.enumerated().map { i, l in
            let next = i + 1 < config.leagues.count ? config.leagues[i + 1] : nil
            let progress: Double
            if rating >= (next?.min ?? Int.max) {
                progress = 1
            } else if rating < l.min {
                progress = 0
            } else if let next {
                progress = Double(rating - l.min) / Double(next.min - l.min)
            } else {
                progress = 1
            }
            return Stop(league: l, seasonReward: config.season?.rewards[l.id] ?? 0, reached: rating >= l.min,
                        isCurrent: l.id == current.id, progress: progress)
        }
    }

    /// Overall position along the road, 0 at the start of the first league, 1 at the top.
    public var overall: Double {
        guard stops.count > 1 else { return 1 }
        let done = stops.dropLast().reduce(0.0) { $0 + $1.progress }
        return done / Double(stops.count - 1)
    }
}
