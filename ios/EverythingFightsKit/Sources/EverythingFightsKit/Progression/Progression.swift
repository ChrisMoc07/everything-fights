import Foundation

/// Something to celebrate. Shown as toasts, in order.
public enum Reward: Sendable, Equatable {
    case xp(Int)
    case levelUp(Int)
    case questComplete(Quest)
    case achievement(String)
    case frameUnlocked(CardFrame)
    /// A fighter type reached a new mastery level.
    case mastery(FighterType, level: Int)
}

/// Things the player did that progression cares about.
public enum GameEvent: Sendable {
    case scanned(FighterType, isNewType: Bool)
    case battle(won: Bool, team: [FighterType], result: BattleEngine.Result)
    case orderPlaced
    case gauntletFloor(Int)
    /// Arena result. Send `.battle` too, for the fight itself.
    case arena(won: Bool, rating: Int)
    /// A direct trade with another player went through.
    case swapped
}

public struct Progression: Codable, Sendable, Equatable {
    public var stats = PlayerStats()
    public var xp = 0
    public var questDay = ""
    public var quests: [Quest] = []
    public var achievements: [String: Date] = [:]
    public var frame: CardFrame = .classic
    /// Mastery XP by fighter type id.
    public var mastery: [String: Int] = [:]
    /// Chosen card finish and flare by fighter type id.
    public var looks: [String: CardLook] = [:]

    public init() {}

    public func masteryXP(_ typeID: String) -> Int { mastery[typeID] ?? 0 }
    public func masteryLevel(_ typeID: String) -> Int { Mastery.level(forXP: masteryXP(typeID)) }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        stats = try c.decodeIfPresent(PlayerStats.self, forKey: .stats) ?? PlayerStats()
        xp = try c.decodeIfPresent(Int.self, forKey: .xp) ?? 0
        questDay = try c.decodeIfPresent(String.self, forKey: .questDay) ?? ""
        quests = try c.decodeIfPresent([Quest].self, forKey: .quests) ?? []
        achievements = try c.decodeIfPresent([String: Date].self, forKey: .achievements) ?? [:]
        frame = (try? c.decodeIfPresent(CardFrame.self, forKey: .frame)) ?? .classic
        mastery = try c.decodeIfPresent([String: Int].self, forKey: .mastery) ?? [:]
        looks = (try? c.decodeIfPresent([String: CardLook].self, forKey: .looks)) ?? [:]
    }

    public var level: Int { TrainerLevel.level(forXP: xp).level }
    public var unlockedFrames: [CardFrame] { CardFrame.allCases.filter { $0.unlockLevel <= level } }

    /// Today's quests, refreshed when the UTC day changes.
    public mutating func refreshQuests(on date: Date, catalog: Catalog) {
        let day = utcDayKey(date)
        if questDay != day {
            questDay = day
            quests = DailyQuests.make(on: date, catalog: catalog)
        }
    }

    public mutating func selectFrame(_ f: CardFrame) {
        if f.unlockLevel <= level { frame = f }
    }

    /// Applies one event; returns what to celebrate.
    @discardableResult
    public mutating func apply(_ event: GameEvent, book: CollectionBook, on date: Date) -> [Reward] {
        let catalog = book.catalog
        refreshQuests(on: date, catalog: catalog)
        let levelBefore = level
        var gained = 0
        var rewards: [Reward] = []

        func advance(_ matches: (Quest.Goal) -> Int?) {
            for i in quests.indices where !quests[i].done {
                guard let value = matches(quests[i].goal) else { continue }
                quests[i].progress = min(quests[i].target, value)
                if quests[i].done {
                    gained += quests[i].rewardXP
                    rewards.append(.questComplete(quests[i]))
                }
            }
        }

        switch event {
        case let .scanned(type, isNew):
            stats.scans += 1
            stats.recordScanDay(date)
            gained += TrainerLevel.XP.scan + (isNew ? TrainerLevel.XP.newType : 0)
            advance { goal in
                switch goal {
                case let .scanFromSet(s) where s == type.set: return Int.max
                case .scanAny: return nil
                default: return nil
                }
            }
            for i in quests.indices where !quests[i].done {
                if case .scanAny = quests[i].goal {
                    quests[i].progress += 1
                    if quests[i].done { gained += quests[i].rewardXP; rewards.append(.questComplete(quests[i])) }
                }
            }
        case let .battle(won, team, result):
            let recap = BattleRecap(result)
            stats.battlesPlayed += 1
            stats.knockouts += recap.knockouts[.left] ?? 0
            stats.crits += result.events.filter { $0.kind == .damage && $0.crit && $0.side == .left }.count
            if won {
                stats.battlesWon += 1
                stats.currentWinStreak += 1
                stats.bestWinStreak = max(stats.bestWinStreak, stats.currentWinStreak)
                gained += TrainerLevel.XP.win
            } else {
                stats.currentWinStreak = 0
                gained += TrainerLevel.XP.loss
            }
            // each type in the team gets mastery once, even if it's in there twice
            for type in Set(team) {
                let before = masteryLevel(type.id)
                mastery[type.id, default: 0] += won ? Mastery.winXP : Mastery.lossXP
                let after = masteryLevel(type.id)
                if after > before { rewards.append(.mastery(type, level: after)) }
                stats.bestMastery = max(stats.bestMastery, after)
            }
            let myCrits = result.events.filter { $0.kind == .damage && $0.crit && $0.side == .left }.count
            for i in quests.indices where !quests[i].done {
                var bump = 0
                switch quests[i].goal {
                case .winBattles: bump = won ? 1 : 0
                case let .winWithElement(e): bump = won && team.contains { $0.element == e } ? 1 : 0
                case .landCrits: bump = myCrits
                default: break
                }
                if bump > 0 {
                    quests[i].progress = min(quests[i].target, quests[i].progress + bump)
                    if quests[i].done { gained += quests[i].rewardXP; rewards.append(.questComplete(quests[i])) }
                }
            }
        case .orderPlaced:
            stats.ordersPlaced += 1
            gained += TrainerLevel.XP.order
            advance { if case .placeOrder = $0 { return 1 } else { return nil } }
        case let .arena(won, rating):
            if won { stats.arenaWins += 1; gained += TrainerLevel.XP.arenaWin }
            stats.arenaBestRating = max(stats.arenaBestRating, rating)
        case .swapped:
            stats.swaps += 1
            gained += TrainerLevel.XP.swap
        case let .gauntletFloor(floor):
            stats.gauntletBest = max(stats.gauntletBest, floor)
            gained += TrainerLevel.XP.gauntletFloor
            advance { if case .gauntletFloor = $0 { return floor } else { return nil } }
        }

        for a in Achievement.all where achievements[a.id] == nil && a.isMet(stats, book) {
            achievements[a.id] = date
            rewards.append(.achievement(a.id))
        }

        xp += gained
        if gained > 0 { rewards.insert(.xp(gained), at: 0) }
        if level > levelBefore {
            rewards.append(.levelUp(level))
            for f in CardFrame.allCases where f.unlockLevel > levelBefore && f.unlockLevel <= level {
                rewards.append(.frameUnlocked(f))
            }
        }
        return rewards
    }
}
