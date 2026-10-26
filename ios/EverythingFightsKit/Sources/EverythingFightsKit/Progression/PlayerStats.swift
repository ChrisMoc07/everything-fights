import Foundation

/// Lifetime counters behind quests, achievements and the profile.
public struct PlayerStats: Codable, Sendable, Equatable {
    public var scans = 0
    public var battlesPlayed = 0
    public var battlesWon = 0
    public var currentWinStreak = 0
    public var bestWinStreak = 0
    public var knockouts = 0
    public var crits = 0
    public var ordersPlaced = 0
    public var gauntletBest = 0
    /// Days in a row with at least one successful scan.
    public var scanStreak = 0
    public var bestScanStreak = 0
    public var lastScanDay: Int?
    public var arenaWins = 0
    public var arenaBestRating = 0
    /// Highest mastery level any one fighter type has reached.
    public var bestMastery = 0
    /// Direct trades you've completed.
    public var swaps = 0

    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        scans = try c.decodeIfPresent(Int.self, forKey: .scans) ?? 0
        battlesPlayed = try c.decodeIfPresent(Int.self, forKey: .battlesPlayed) ?? 0
        battlesWon = try c.decodeIfPresent(Int.self, forKey: .battlesWon) ?? 0
        currentWinStreak = try c.decodeIfPresent(Int.self, forKey: .currentWinStreak) ?? 0
        bestWinStreak = try c.decodeIfPresent(Int.self, forKey: .bestWinStreak) ?? 0
        knockouts = try c.decodeIfPresent(Int.self, forKey: .knockouts) ?? 0
        crits = try c.decodeIfPresent(Int.self, forKey: .crits) ?? 0
        ordersPlaced = try c.decodeIfPresent(Int.self, forKey: .ordersPlaced) ?? 0
        gauntletBest = try c.decodeIfPresent(Int.self, forKey: .gauntletBest) ?? 0
        scanStreak = try c.decodeIfPresent(Int.self, forKey: .scanStreak) ?? 0
        bestScanStreak = try c.decodeIfPresent(Int.self, forKey: .bestScanStreak) ?? 0
        lastScanDay = try c.decodeIfPresent(Int.self, forKey: .lastScanDay)
        arenaWins = try c.decodeIfPresent(Int.self, forKey: .arenaWins) ?? 0
        arenaBestRating = try c.decodeIfPresent(Int.self, forKey: .arenaBestRating) ?? 0
        bestMastery = try c.decodeIfPresent(Int.self, forKey: .bestMastery) ?? 0
        swaps = try c.decodeIfPresent(Int.self, forKey: .swaps) ?? 0
    }

    /// The streak as it stands today: a missed day breaks it even before the next scan.
    public func liveScanStreak(on date: Date) -> Int {
        guard let last = lastScanDay else { return 0 }
        return utcDayNumber(date) - last <= 1 ? scanStreak : 0
    }

    mutating func recordScanDay(_ date: Date) {
        let today = utcDayNumber(date)
        switch lastScanDay {
        case today?: return
        case (today - 1)?: scanStreak += 1
        default: scanStreak = 1
        }
        lastScanDay = today
        bestScanStreak = max(bestScanStreak, scanStreak)
    }
}
