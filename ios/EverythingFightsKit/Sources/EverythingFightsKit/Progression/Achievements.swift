import Foundation

public struct Achievement: Sendable, Identifiable, Equatable {
    public let id: String
    public let title: String
    public let detail: String
    public let symbol: String
    /// Progress toward it, 0...target.
    let measure: @Sendable (PlayerStats, CollectionBook) -> Int
    public let target: Int

    public static func == (a: Achievement, b: Achievement) -> Bool { a.id == b.id }

    public func progress(_ stats: PlayerStats, _ book: CollectionBook) -> Int { min(target, measure(stats, book)) }
    public func isMet(_ stats: PlayerStats, _ book: CollectionBook) -> Bool { measure(stats, book) >= target }

    static func found(_ tier: Tier) -> @Sendable (PlayerStats, CollectionBook) -> Int {
        { _, book in book.cards.contains { book.catalog.type($0.typeID)?.tier ?? .common >= tier } ? 1 : 0 }
    }

    public static let all: [Achievement] = [
        .init(id: "first_find", title: "First Find", detail: "Scan your first fighter.", symbol: "camera.viewfinder",
              measure: { s, _ in s.scans }, target: 1),
        .init(id: "collector_10", title: "Collector", detail: "Discover 10 different fighters.", symbol: "square.grid.3x3.fill",
              measure: { _, b in b.discoveredCount }, target: 10),
        .init(id: "set_complete", title: "Full Set", detail: "Discover every fighter in a set.", symbol: "checkmark.seal.fill",
              measure: { _, b in b.progress().contains { $0.discovered == $0.total } ? 1 : 0 }, target: 1),
        .init(id: "completionist", title: "Everything", detail: "Discover all 30 fighters.", symbol: "crown.fill",
              measure: { _, b in b.discoveredCount }, target: 30),
        .init(id: "rare_find", title: "Lucky", detail: "Find a rare fighter.", symbol: "star.fill",
              measure: found(.rare), target: 1),
        .init(id: "epic_find", title: "Shiny", detail: "Find an epic fighter.", symbol: "sparkles",
              measure: found(.epic), target: 1),
        .init(id: "legendary_find", title: "Legend", detail: "Find the legendary fighter.", symbol: "crown",
              measure: found(.legendary), target: 1),
        .init(id: "first_win", title: "First Blood", detail: "Win a battle.", symbol: "trophy.fill",
              measure: { s, _ in s.battlesWon }, target: 1),
        .init(id: "wins_25", title: "Veteran", detail: "Win 25 battles.", symbol: "medal.fill",
              measure: { s, _ in s.battlesWon }, target: 25),
        .init(id: "win_streak_5", title: "Unstoppable", detail: "Win 5 battles in a row.", symbol: "flame.fill",
              measure: { s, _ in s.bestWinStreak }, target: 5),
        .init(id: "scan_streak_3", title: "Habit", detail: "Scan 3 days in a row.", symbol: "calendar",
              measure: { s, _ in s.bestScanStreak }, target: 3),
        .init(id: "scan_streak_7", title: "Devoted", detail: "Scan 7 days in a row.", symbol: "calendar.badge.checkmark",
              measure: { s, _ in s.bestScanStreak }, target: 7),
        .init(id: "trader", title: "Open for Business", detail: "Place an order on the market.", symbol: "chart.line.uptrend.xyaxis",
              measure: { s, _ in s.ordersPlaced }, target: 1),
        .init(id: "gauntlet_5", title: "Climber", detail: "Reach Gauntlet floor 5.", symbol: "flag.checkered",
              measure: { s, _ in s.gauntletBest }, target: 5),
        .init(id: "gauntlet_10", title: "Summit", detail: "Reach Gauntlet floor 10.", symbol: "mountain.2.fill",
              measure: { s, _ in s.gauntletBest }, target: 10),
        .init(id: "crits_25", title: "Sharpshooter", detail: "Land 25 critical hits.", symbol: "burst.fill",
              measure: { s, _ in s.crits }, target: 25),
        .init(id: "arena_win", title: "Gladiator", detail: "Win an Arena match against another player.", symbol: "shield.lefthalf.filled",
              measure: { s, _ in s.arenaWins }, target: 1),
        .init(id: "arena_gold", title: "Gold League", detail: "Reach Gold in the Arena.", symbol: "rosette",
              measure: { s, b in s.arenaBestRating >= (b.catalog.arena.leagues.first { $0.id == "gold" }?.min ?? 1250) ? 1 : 0 }, target: 1),
        .init(id: "arena_champion", title: "Champion", detail: "Reach the Champion league.", symbol: "crown.fill",
              measure: { s, b in s.arenaBestRating >= (b.catalog.arena.leagues.last?.min ?? 1700) ? 1 : 0 }, target: 1),
        .init(id: "dealmaker", title: "Dealmaker", detail: "Complete a direct trade with another player.", symbol: "arrow.left.arrow.right.circle.fill",
              measure: { s, _ in s.swaps }, target: 1),
        .init(id: "mastery_3", title: "Specialist", detail: "Get any fighter to Veteran mastery.", symbol: "star.leadinghalf.filled",
              measure: { s, _ in s.bestMastery }, target: 3),
        .init(id: "mastery_max", title: "Grandmaster", detail: "Get any fighter to Master.", symbol: "star.circle.fill",
              measure: { s, _ in s.bestMastery }, target: Mastery.maxLevel),
    ]
}
