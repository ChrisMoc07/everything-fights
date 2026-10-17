import Foundation

/// How a catalog slot looks in the collection book.
public enum SlotState: Equatable, Sendable {
    /// Never found. Shows a silhouette that glows in its rarity color (none for commons).
    case missing(glow: String?, symbol: String)
    /// Found before, but none owned right now (e.g. sold). Shows the photo, greyed, with "sold".
    case discoveredNotOwned(cards: Int)
    /// Owned: at least one personal card whose unit hasn't been sold.
    case owned(cards: Int)
}

public struct SetProgress: Equatable, Sendable {
    public let set: FighterSet
    public let discovered: Int
    public let owned: Int
    public let total: Int
    public var complete: Bool { owned == total }
}

/// The player's collection: personal cards plus how many tradable units they own per type.
/// "Discovered" and "owned" are kept separate so selling never fakes progress.
public struct CollectionBook: Sendable {
    public let catalog: Catalog
    public private(set) var cards: [PersonalCard]
    /// Units owned per type id, as last confirmed by the server (or local cards before sync).
    public private(set) var ownedUnits: [String: Int]

    public init(catalog: Catalog, cards: [PersonalCard] = [], ownedUnits: [String: Int] = [:]) {
        self.catalog = catalog
        self.cards = cards
        self.ownedUnits = ownedUnits
    }

    public mutating func add(_ card: PersonalCard) {
        cards.append(card)
        if ownedUnits[card.typeID] == nil || ownedUnits[card.typeID] == 0 {
            // a fresh local find counts as owned until the server says otherwise
            ownedUnits[card.typeID] = max(ownedUnits[card.typeID] ?? 0, 1)
        }
    }

    public mutating func update(_ card: PersonalCard) {
        if let i = cards.firstIndex(where: { $0.id == card.id }) { cards[i] = card }
    }

    /// Replace owned counts with the server's holdings (market name -> owned).
    public mutating func applyServerHoldings(_ holdings: [String: Int]) {
        var owned: [String: Int] = [:]
        for t in catalog.types { owned[t.id] = holdings[catalog.market(for: t)] ?? 0 }
        // unsynced local finds still count until their claim resolves
        for c in cards where c.claim == .local || c.claim == .pending { owned[c.typeID] = max(owned[c.typeID] ?? 0, 1) }
        ownedUnits = owned
    }

    public func cards(of typeID: String) -> [PersonalCard] { cards.filter { $0.typeID == typeID } }

    public func state(of type: FighterType) -> SlotState {
        let n = cards(of: type.id).count
        if (ownedUnits[type.id] ?? 0) > 0 { return .owned(cards: n) }
        if n > 0 { return .discoveredNotOwned(cards: n) }
        let info = catalog.info(type.tier)
        return .missing(glow: info.glow, symbol: info.symbol)
    }

    public func progress() -> [SetProgress] {
        catalog.sets.map { s in
            let types = catalog.types(in: s.id)
            return SetProgress(
                set: s,
                discovered: types.filter { !cards(of: $0.id).isEmpty }.count,
                owned: types.filter { (ownedUnits[$0.id] ?? 0) > 0 }.count,
                total: types.count
            )
        }
    }

    public var discoveredCount: Int { Set(cards.map(\.typeID)).count }

    /// Rarest types the player hasn't found yet: what the glowing slots are pointing at.
    public func mostWanted(limit: Int = 3) -> [FighterType] {
        catalog.types
            .filter { cards(of: $0.id).isEmpty }
            .sorted { ($0.tier, $0.catalogValue) > ($1.tier, $1.catalogValue) }
            .prefix(limit)
            .map { $0 }
    }
}

/// One featured set per day, the same for every player, rotating through the sets.
public struct DailyTheme: Sendable {
    public static func set(on date: Date, catalog: Catalog, calendar: Calendar = Calendar(identifier: .gregorian)) -> FighterSet {
        var cal = calendar
        cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.ordinality(of: .day, in: .era, for: date) ?? 0
        return catalog.sets[day % catalog.sets.count]
    }
}

/// Free scans per day, counted on the device. (Tradable units are separately limited by the server.)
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
